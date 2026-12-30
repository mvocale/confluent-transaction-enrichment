# Grounding service (Cloud Run, Java)

Piccolo servizio che fa da intermediario tra Flink e i servizi Google quando Flink non può chiamarli direttamente,
per esempio perché Vertex AI Search e Places API sono dentro un perimetro VPC Service Controls.

```
Flink --> topic grounding_request --> servizio (Cloud Run) --> Places API / Vertex AI Search
Flink <-- topic grounding_response <-- servizio
```

Flink scrive le richieste con una `INSERT` (`sql/85-grounding-requests.sql`) e fa il join con le risposte (`sql/86-grounding-join.sql`).
Topic, schemi e statement Flink restano gli stessi anche quando, in futuro, il servizio sarà sostituito da una tabella esterna di Flink.

## Messaggi

Richiesta: `{"id":"r1","type":"places|search|gemini","query":"Esselunga Milano"}`. Con `gemini` la `query` è la causale: la risposta contiene `merchant`, `category` e `city` (o un errore `AI_INVALID_JSON`).

Risposta: `{"id":"r1","type":"places","status":"OK","hits":3,"name":"...","address":"...","types":"[...]"}`
oppure `{"id":"r2","type":"search","status":"ERROR","error":"..."}`. La chiave del messaggio di risposta è l'`id`.

## Comportamento

- Consumer Kafka con commit manuale dopo la scrittura delle risposte: consegna at-least-once, una richiesta riletta produce la stessa risposta.
- Producer idempotente con `acks=all`.
- Le richieste di un lotto sono elaborate in parallelo (`CONCURRENCY`) e le risposte scritte nell'ordine di arrivo; con Places a circa 200 ms ogni istanza regge decine di richieste al secondo.
- Chiusura ordinata su SIGTERM: termina il lotto in corso, scrive le risposte, fa il commit ed esce dal gruppo.
- Nei log solo id, tipo ed esito (classe dell'errore e stato HTTP): mai il testo della richiesta o della risposta del modello.
- Con `gemini` la risposta riporta anche `tokens_in` e `tokens_out`, per stimare il costo per transazione.
- Retry con backoff esponenziale su 429 e 5xx (4 tentativi). Gli errori definitivi diventano una risposta `ERROR`, non bloccano il consumer.
- Credenziali Google: Application Default Credentials del service account di Cloud Run. Il token si rinnova da solo.
- Il secret di Kafka sta in Secret Manager. Nessuna chiave nel codice o nell'immagine.
- Un'istanza sempre attiva con CPU sempre allocata: un consumer Kafka non scala a zero.

## Configurazione (variabili d'ambiente)

`KAFKA_BOOTSTRAP`, `KAFKA_API_KEY`, `KAFKA_API_SECRET`, `GCP_PROJECT`, `GCP_PROJECT_NUMBER` obbligatorie.
`VERTEX_LOCATION` (`europe-west8`), `GEMINI_MODEL` (`gemini-2.5-flash`), `REQUEST_TOPIC` (`grounding_request`), `RESPONSE_TOPIC` (`grounding_response`), `GROUP_ID`, `DATA_STORE_ID`, `PORT`, `CONCURRENCY` (8) facoltative.

## Build e deploy

```bash
scripts/grounding-deploy.sh <project-id> [region]   # Cloud Build + Terraform (Cloud Run, Secret Manager, service account)
scripts/grounding-test.sh                           # richieste da Flink, risposte in join
```

## Esito delle prove

- Il tipo `gemini` (Gemini su Vertex AI, dentro il perimetro) compila ma **non è stato provato end to end**: il ruolo `roles/aiplatform.user` per il service account e la disponibilità del modello nella location scelta vanno verificati.

- Il percorso completo Flink → Kafka → Cloud Run → Places → Kafka → Flink funziona.
- **Search da Cloud Run, nel progetto di prova, ha dato 403 VPC Service Controls**, come da Flink. Il progetto è protetto da un perimetro e l'identità del service account non è tra quelle ammesse: non basta essere "dentro" il progetto. Abbiamo provato anche l'uscita da una VPC con Private Google Access e DNS verso `private.googleapis.com` (`vpc_egress = true` nel Terraform): nel nostro progetto non ha cambiato il risultato.
- Per il perimetro del cliente servono, in generale, una regola di ingresso nel perimetro per il service account del servizio, oppure un access level che lo includa, e la rete configurata con Private Google Access o PSC verso le API Google. Va concordato con chi gestisce il perimetro.

> Esempio dimostrativo, non per la produzione: manca un test automatico, la gestione delle quote è minima e non c'è osservabilità oltre ai log.
