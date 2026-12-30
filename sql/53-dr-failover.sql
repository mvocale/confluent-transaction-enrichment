-- Failover test: the statement is re-created on the DR cluster after the mirror topics are promoted. It reads
-- raw-tx-json from a timestamp (${REPLAY_FROM_MS}, a little before the last output seen on the primary) and the
-- mirrored merchant_cache. The overlap is reprocessed: consumers of the output must tolerate duplicates.
INSERT INTO lat_out
SELECT CONCAT_WS(',', r.transaction_id, r.booking_ts)
FROM (
  SELECT JSON_VALUE(CAST(val AS STRING),'$.transaction_id') AS transaction_id,
         JSON_VALUE(CAST(val AS STRING),'$.booking_ts') AS booking_ts,
         UPPER(TRIM(REGEXP_REPLACE(REGEXP_REPLACE(JSON_VALUE(CAST(val AS STRING),'$.causale'),'^PAGAMENTO (POS|ONLINE) ',''),' [0-9]{6} [0-9]+/[0-9]+ CARTA \*[0-9]+$',''))) AS merchant_key
  FROM `raw-tx-json` /*+ OPTIONS('scan.startup.mode'='timestamp','scan.startup.timestamp-millis'='${REPLAY_FROM_MS}') */
) r
LEFT JOIN LATERAL SNAPSHOT(input => TABLE merchant_cache, on_time => DESCRIPTOR($rowtime), load_completed_idle_timeout => INTERVAL '1' MINUTE) AS m
ON r.merchant_key = m.merchant_key
WHERE m.merchant_key IS NOT NULL;
