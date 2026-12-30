-- End-to-end latency. The statement writes "transaction_id,booking_ts" to lat_out once the row is enriched;
-- scripts/LatencyProbe.java reads lat_out and measures the wall clock at reception minus booking_ts, as a
-- read_committed consumer (exactly-once) and as a read_uncommitted one. Run it, then produce live traffic.
INSERT INTO lat_out
SELECT CONCAT_WS(',', transaction_id, booking_ts)
FROM (
  SELECT JSON_VALUE(CAST(j.val AS STRING),'$.transaction_id') AS transaction_id, JSON_VALUE(CAST(j.val AS STRING),'$.booking_ts') AS booking_ts,
         a.`response` AS resp
  FROM `raw-tx-json` /*+ OPTIONS('scan.startup.mode'='latest-offset') */ j,
  LATERAL TABLE(AI_COMPLETE(`system.google.gemini-3.5-flash`,
    CONCAT('Estrai dalla causale un JSON con le chiavi merchant, categoria e citta. Rispondi solo con il JSON su una riga. Causale: ',
           JSON_VALUE(CAST(j.val AS STRING),'$.causale')))) AS a
);
