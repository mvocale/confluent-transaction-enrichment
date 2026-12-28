-- End-to-end latency: Kafka record time of the input message vs. processing time of the enriched row.
-- Run it, then produce live traffic. Compare with and without:
--   --prop kafka.consumer.isolation-level=read-uncommitted  (at-least-once downstream reads)
INSERT INTO lat_out
SELECT CONCAT_WS(',', transaction_id, CAST(TIMESTAMPDIFF(SECOND, ts, CURRENT_TIMESTAMP) AS STRING))
FROM (
  SELECT JSON_VALUE(CAST(j.val AS STRING),'$.transaction_id') AS transaction_id, j.`$rowtime` AS ts,
         a.`response` AS resp
  FROM `raw-tx-json` /*+ OPTIONS('scan.startup.mode'='latest-offset') */ j,
  LATERAL TABLE(AI_COMPLETE(`system.google.gemini-3.5-flash`,
    CONCAT('Estrai dalla causale un JSON con le chiavi merchant, categoria e citta. Rispondi solo con il JSON su una riga. Causale: ',
           JSON_VALUE(CAST(j.val AS STRING),'$.causale')))) AS a
);
