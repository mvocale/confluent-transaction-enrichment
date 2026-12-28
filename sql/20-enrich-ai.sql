-- Enrichment with the managed Gemini model (AI_COMPLETE): no credentials needed.
INSERT INTO enriched_tx
SELECT account_id, transaction_id, booking_ts, amount, channel, causale,
  JSON_VALUE(j,'$.merchant'), JSON_VALUE(j,'$.categoria'), JSON_VALUE(j,'$.citta'), resp
FROM (
  SELECT r.*, a.`response` AS resp, REGEXP_EXTRACT(a.`response`,'\{[^}]*\}',0) AS j
  FROM raw_tx r,
  LATERAL TABLE(AI_COMPLETE(`system.google.gemini-3.5-flash`,
    CONCAT('Estrai dalla causale bancaria un JSON con le chiavi merchant, categoria (una tra: supermercato, ristorazione, carburante, farmacia, shopping, altro) e citta. Rispondi solo con il JSON su una riga, senza altro testo. Causale: ', r.causale))) AS a
);
