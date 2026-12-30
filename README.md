# Arricchimento di transazioni bancarie su Confluent Cloud

Progetto dimostrativo che riproduce, con Terraform e Flink SQL, una pipeline di arricchimento di transazioni:
le causali grezze arrivano su un topic Kafka, Flink le arricchisce con Gemini (merchant, categoria, città),
usa una cache dei merchant su topic compattato, instrada gli errori su una dead letter queue e permette il replay dei messaggi storici.

Tutto gira su Confluent Cloud, in una region Google Cloud (di default **Milano, europe-west8**), con un cluster **Standard single-zone**.
I dati sono sintetici e vengono prodotti con [jr](https://jrnd.io).

> Progetto di prova, non una soluzione pronta per la produzione. I valori di latenza e di costo citati sono indicativi.

## Che cosa viene creato

| Livello | Risorse |
|---|---|
| Terraform | ambiente con Stream Governance Essentials, cluster Kafka Standard single-zone, pool Flink, service account con le API key (Kafka, Schema Registry, Flink), topic di ingresso `raw-tx-json` |
| Terraform (DDL Flink) | tabelle `raw_tx`, `enriched_tx`, `merchant_cache` (topic compattato), `dlq_tx`, `ai_out`, `probe`, `lat_out` |
| Script | produzione dei dati con jr, avvio delle pipeline Flink via REST API, verifiche, stop |
| Opzionale (Google) | datastore Vertex AI Search con merchant sintetici, chiamate a Places API e Vertex AI Search da Flink |
| Opzionale (Cloud Run) | servizio Java (`grounding-service/`) che chiama Places e Vertex AI Search al posto di Flink, con richieste e risposte su topic |

## Prerequisiti

- Account Confluent Cloud con una **Cloud API key** (ambito "Cloud resource management") e i diritti per creare ambienti.
- Region con Flink e Managed Model Inference disponibili (da verificare nella documentazione di Confluent Cloud).
- Terraform >= 1.5, Python 3, `curl`, [jr](https://jrnd.io/docs/kafka/) installato.
- Solo per la parte Google: `gcloud` con login attivo e un progetto in cui puoi abilitare le API.

## Avvio rapido

```bash
export TF_VAR_confluent_cloud_api_key=...      # non finiscono mai su file tracciati
export TF_VAR_confluent_cloud_api_secret=...

terraform -chdir=terraform init
terraform -chdir=terraform apply               # ~6 minuti

scripts/demo.sh 60                             # scenario completo, ~10 minuti
scripts/stop-all.sh                            # ferma gli statement Flink
terraform -chdir=terraform destroy             # elimina tutto
```

Per cambiare nome, region o dimensione del pool: `terraform/variables.tf` oppure un `terraform.tfvars` (vedi `terraform.tfvars.example`).

## Che cosa dimostra `scripts/demo.sh`

| Passo | File SQL | Esito atteso (60 transazioni) |
|---|---|---|
| Produzione con jr su `raw-tx-json` | `producer/tx.json.tmpl` | 60 messaggi |
| Tipizzazione JSON → `raw_tx` (Avro) | `sql/10-ingest.sql` | statement RUNNING |
| Arricchimento con Gemini gestito (`AI_COMPLETE`, nessuna credenziale) | `sql/20-enrich-ai.sql` | 60 righe in `enriched_tx` |
| Riempimento della cache: una chiamata Gemini per merchant distinto | `sql/30-cache-fill.sql` | 9 merchant in `merchant_cache` |
| DLQ: risposte non JSON instradate su `dlq_tx` | `sql/40-ai-out.sql`, `sql/41-dlq-routing.sql` | 6 righe nella DLQ (le causali con "BAR") |
| Lookup sulla cache con il join snapshot | `sql/31-enrich-snapshot.sql` | 60 HIT, 0 MISS |
| Replay da timestamp | `sql/60-replay.sql` | 60 messaggi distinti rielaborati (verificato dallo script) |

A fine corsa lo script esegue i controlli (righe arricchite, merchant in cache, HIT e MISS, DLQ, replay) e termina con codice diverso da zero se uno fallisce.

Altri file da usare a mano con `scripts/flink.py run <file> ...`:

- `sql/32-miss-path.sql`, `sql/34-cache-from-response.sql`: percorso dei merchant nuovi. La prima transazione di un merchant sconosciuto chiede a Gemini (tipo `gemini` del servizio, id = chiave del merchant), tutte le transazioni in attesa si arricchiscono con la risposta e la cache si aggiorna. Provare con `TEMPLATE=producer/tx-new-merchants.json.tmpl scripts/produce.sh 12 2`. Serve traffico continuo: con poche transazioni su partizioni ferme il watermark non avanza.
- Latenza, con `scripts/LatencyProbe.java` (Java 21, vedi l'intestazione del file): legge `lat_out` come consumer `read_committed` e `read_uncommitted` e stampa p50, p90, p99. `sql/50-latency.sql` misura il percorso con `AI_COMPLETE` su ogni riga, `sql/51-latency-hit.sql` il percorso con merchant in cache dopo l'ingest, `sql/52-latency-hit-single.sql` lo stesso in un solo statement.
- `sql/70-snapshot-query.sql`: lettura limitata del contenuto, con `--prop sql.snapshot.mode=now`.
- `sql/80-model.sql`, `sql/81-ml-predict.sql`: variante con modello registrato e `ML_PREDICT` (timeout, retry e parallelismo configurabili: con `max_parallelism` 20 la prova ha smaltito circa 7 righe al secondo, contro meno di 1 al secondo di `AI_COMPLETE` con la configurazione predefinita).

## Cose da sapere (emerse durante le prove)

- **Cache e join.** Il join temporale classico (`FOR SYSTEM_TIME AS OF`) su una cache appena riempita restituisce solo miss. Il join `SNAPSHOT` carica prima il topic compattato e poi legge il flusso: nella prova i primi risultati arrivano dopo 1-3 minuti (fase di caricamento).
- **Chiave della cache.** Gemini restituisce grafie diverse dello stesso merchant: la cache usa una chiave normalizzata (`merchant_key`), non il nome restituito dal modello.
- **Deduplica per il riempimento.** Nella query `30-cache-fill.sql` la deduplica ordina per l'attributo temporale (`booking_ts`): ordinando per `$rowtime` la query viene rifiutata perché `AI_COMPLETE` non è deterministico.
- **DLQ.** La DLQ nativa di Flink copre solo gli errori di deserializzazione. Per risposte non valide del modello si usa un topic scritto da Flink (`dlq_tx`).
- **Latenza.** Con la consegna exactly-once, Flink conferma le transazioni circa ogni minuto: nella prova 48-89 s. Con `read-uncommitted` a valle: 6-32 s, mediana circa 20 s (300 transazioni a 10 al secondo, valori da prova dimostrativa, migliorabili con ottimizzazioni).
- **Tabelle esterne REST.** `KEY_SEARCH_AGG` funziona con GET e POST e con header personalizzati. Con `PRIMARY KEY` la risposta deve ripetere la chiave: Places non lo fa, quindi la tabella non ha chiave primaria. Le chiamate sono asincrone: vanno eseguite come `INSERT` in streaming, non come query snapshot.
- **Autenticazione verso Google.** La connessione REST accetta un token bearer, basic oppure OAuth2 con client credentials; l'endpoint di Google non offre quest'ultimo flusso per i service account. Un token OAuth di `gcloud` scade in circa un'ora, va bene per una prova. Le credenziali di uno statement attivo non si rinnovano: alla scadenza le chiamate falliscono con 403 e lo statement va riavviato. La connessione a Vertex AI richiede una chiave di service account, senza alternative senza chiave. In produzione serve un intermediario che gestisca le credenziali, come il servizio nel perimetro di `grounding-service/`. Le API key possono essere vietate dalle policy dell'organizzazione.
- **VPC Service Controls.** Se Vertex AI Search e Places sono dentro un perimetro VPC-SC, le chiamate da Flink vengono bloccate (403), perché l'uscita di Flink su GCP passa dalla rete pubblica. In quel caso si può usare un piccolo servizio dentro il perimetro che dialoga con Flink tramite topic (richieste e risposte). Nel progetto usato per le prove Places ha funzionato, Vertex AI Search è stato bloccato dal perimetro.
- **jr.** Serve solo a produrre dati di prova. In un caso reale i producer usano le librerie client standard di Confluent.

## Parte Google (opzionale)

```bash
gcloud auth login
scripts/google-setup.sh <project-id>        # datastore Vertex AI Search + 9 merchant sintetici
scripts/google-test.sh  <project-id>        # chiama Places e Search da Flink, poi elimina le connessioni
terraform -chdir=google/terraform destroy -var project_id=<project-id>
```

Lo script di test usa il tuo token `gcloud` per creare una connessione REST di Flink e la elimina alla fine.

## Servizio Cloud Run per Search e Places (opzionale)

Se Vertex AI Search e Places sono dentro un perimetro VPC-SC, Flink non può chiamarli. In quel caso `grounding-service/` fa da intermediario:
Flink scrive le richieste su un topic, il servizio le esegue con il proprio service account e risponde su un altro topic.
Dettagli, formato dei messaggi e limiti in [grounding-service/README.md](grounding-service/README.md).

```bash
scripts/google-setup.sh   <project-id>     # datastore con i merchant sintetici
scripts/grounding-deploy.sh <project-id>   # build, deploy su Cloud Run
scripts/grounding-test.sh                  # Flink -> Kafka -> Cloud Run -> Places -> Kafka -> Flink
```

Esito nel progetto di prova: il percorso funziona con Places. Vertex AI Search ha risposto 403 VPC-SC anche da Cloud Run, quindi non è stato validato.

## Struttura

```
terraform/   ambiente, cluster, pool Flink, service account, API key, topic, DDL
sql/         DDL (01-07) e statement delle pipeline (10-81)
scripts/     env.sh, flink.py (client REST), produce.sh, demo.sh, stop-all.sh, google-*.sh
producer/    template jr delle transazioni
grounding-service/  servizio Java per Cloud Run (opzionale)
google/      Terraform (datastore, Cloud Run, Secret Manager) e SQL della parte opzionale
```

## Sicurezza

- Nessuna chiave nel repository: le credenziali arrivano da variabili d'ambiente e dall'output di Terraform, tenute solo in memoria.
- `*.tfstate` e `*.tfvars` sono ignorati da git. Lo stato di Terraform contiene i secret delle API key: non committarlo.
- Il secret di Kafka passa dallo stato di Terraform (Secret Manager): lo stato è locale e ignorato da git.
- Il service account della demo ha il ruolo `EnvironmentAdmin` per semplicità. In produzione usare ruoli più stretti.

## Costi

Cluster Standard e pool Flink hanno un costo orario. Eseguire `terraform destroy` a fine prova.

## Licenza

Apache License 2.0, vedi [LICENSE](LICENSE).
