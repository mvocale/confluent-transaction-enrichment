-- Same as 51-latency-hit.sql in one statement: parsing of the raw JSON and cache join together, with no
-- transactional topic (raw_tx) between two statements. Compare the two to see what the extra hop costs.
INSERT INTO lat_out
SELECT CONCAT_WS(',', r.transaction_id, r.booking_ts)
FROM (
  SELECT JSON_VALUE(CAST(val AS STRING),'$.transaction_id') AS transaction_id,
         JSON_VALUE(CAST(val AS STRING),'$.booking_ts') AS booking_ts,
         UPPER(TRIM(REGEXP_REPLACE(REGEXP_REPLACE(JSON_VALUE(CAST(val AS STRING),'$.causale'),'^PAGAMENTO (POS|ONLINE) ',''),' [0-9]{6} [0-9]+/[0-9]+ CARTA \*[0-9]+$',''))) AS merchant_key
  FROM `raw-tx-json` /*+ OPTIONS('scan.startup.mode'='latest-offset') */
) r
LEFT JOIN LATERAL SNAPSHOT(input => TABLE merchant_cache, on_time => DESCRIPTOR($rowtime), load_completed_idle_timeout => INTERVAL '1' MINUTE) AS m
ON r.merchant_key = m.merchant_key
WHERE m.merchant_key IS NOT NULL;
