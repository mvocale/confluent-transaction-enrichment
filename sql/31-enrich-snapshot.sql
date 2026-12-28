-- Cache lookup with the snapshot join: the compacted topic is loaded first, then the stream is joined.
-- (A classic FOR SYSTEM_TIME AS OF temporal join returned only misses on a freshly filled cache.)
INSERT INTO probe
SELECT CONCAT_WS(' | ', 'SNAP', r.transaction_id, CASE WHEN m.merchant_key IS NULL THEN 'MISS' ELSE 'HIT' END, m.merchant, m.category)
FROM (SELECT *, UPPER(TRIM(REGEXP_REPLACE(REGEXP_REPLACE(causale,'^PAGAMENTO (POS|ONLINE) ',''),' [0-9]{6} [0-9]+/[0-9]+ CARTA \*[0-9]+$',''))) AS merchant_key FROM raw_tx) r
LEFT JOIN LATERAL SNAPSHOT(input => TABLE merchant_cache, on_time => DESCRIPTOR($rowtime), load_completed_idle_timeout => INTERVAL '1' MINUTE) AS m
ON r.merchant_key = m.merchant_key;
