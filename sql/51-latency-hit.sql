-- Latency of the main path: the merchant is already in the cache (HIT), no AI call. The cache is read with the
-- snapshot join. Writes "transaction_id,booking_ts" to lat_out when the row has been enriched, for LatencyProbe.
-- Needs sql/10-ingest.sql running. Start it, wait for the snapshot load (1-3 min), then produce live traffic.
INSERT INTO lat_out
SELECT CONCAT_WS(',', r.transaction_id, CAST(r.booking_ts AS STRING))
FROM (
  SELECT *, UPPER(TRIM(REGEXP_REPLACE(REGEXP_REPLACE(causale,'^PAGAMENTO (POS|ONLINE) ',''),' [0-9]{6} [0-9]+/[0-9]+ CARTA \*[0-9]+$',''))) AS merchant_key
  FROM raw_tx /*+ OPTIONS('scan.startup.mode'='latest-offset') */
) r
LEFT JOIN LATERAL SNAPSHOT(input => TABLE merchant_cache, on_time => DESCRIPTOR($rowtime), load_completed_idle_timeout => INTERVAL '1' MINUTE) AS m
ON r.merchant_key = m.merchant_key
WHERE m.merchant_key IS NOT NULL;
