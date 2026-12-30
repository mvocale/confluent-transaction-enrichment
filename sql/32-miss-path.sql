-- Cache miss path. The snapshot join loads the cache once, so a merchant that is not in it stays a MISS for
-- the life of the statement. Misses are therefore not retried against the cache: the answer of the grounding
-- service (Gemini, from inside the perimeter) is joined back to the transactions that were waiting for it.
--   1. the first transaction of every unknown merchant asks the service (id = merchant key)
--   2. every transaction of an unknown merchant is enriched with the answer
--   3. a failed answer sends those transactions to the DLQ
-- Run 34-cache-from-response.sql as well, so the next run (or restart) finds the merchant in the cache.
-- Set a state TTL on the statement (sql.state-ttl) so that waiting transactions do not live forever.
EXECUTE STATEMENT SET BEGIN

INSERT INTO grounding_request
SELECT JSON_OBJECT('id' VALUE d.merchant_key, 'type' VALUE 'gemini', 'query' VALUE d.causale)
FROM (
  SELECT merchant_key, causale FROM (
    SELECT UPPER(TRIM(REGEXP_REPLACE(REGEXP_REPLACE(causale,'^PAGAMENTO (POS|ONLINE) ',''),' [0-9]{6} [0-9]+/[0-9]+ CARTA \*[0-9]+$',''))) AS merchant_key, causale,
           ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(REGEXP_REPLACE(REGEXP_REPLACE(causale,'^PAGAMENTO (POS|ONLINE) ',''),' [0-9]{6} [0-9]+/[0-9]+ CARTA \*[0-9]+$',''))) ORDER BY booking_ts ASC) AS rn
    FROM raw_tx) WHERE rn = 1
) d
LEFT JOIN LATERAL SNAPSHOT(input => TABLE merchant_cache, on_time => DESCRIPTOR($rowtime), load_completed_idle_timeout => INTERVAL '1' MINUTE) AS m
ON d.merchant_key = m.merchant_key
WHERE m.merchant_key IS NULL;

INSERT INTO enriched_tx
SELECT t.account_id, t.transaction_id, t.booking_ts, t.amount, t.channel, t.causale,
       JSON_VALUE(s.val,'$.merchant'), JSON_VALUE(s.val,'$.category'), JSON_VALUE(s.val,'$.city'), s.val
FROM (
  SELECT r.account_id, r.transaction_id, r.booking_ts, r.amount, r.channel, r.causale, r.merchant_key
  FROM (SELECT *, UPPER(TRIM(REGEXP_REPLACE(REGEXP_REPLACE(causale,'^PAGAMENTO (POS|ONLINE) ',''),' [0-9]{6} [0-9]+/[0-9]+ CARTA \*[0-9]+$',''))) AS merchant_key FROM raw_tx) r
  LEFT JOIN LATERAL SNAPSHOT(input => TABLE merchant_cache, on_time => DESCRIPTOR($rowtime), load_completed_idle_timeout => INTERVAL '1' MINUTE) AS m
  ON r.merchant_key = m.merchant_key
  WHERE m.merchant_key IS NULL
) t
JOIN grounding_response s
  ON t.merchant_key = JSON_VALUE(s.val,'$.id')
 AND JSON_VALUE(s.val,'$.type') = 'gemini' AND JSON_VALUE(s.val,'$.status') = 'OK';

INSERT INTO dlq_tx
SELECT t.transaction_id, t.causale, 'GROUNDING_ERROR', s.val, CURRENT_TIMESTAMP
FROM (
  SELECT r.transaction_id, r.causale, r.merchant_key
  FROM (SELECT *, UPPER(TRIM(REGEXP_REPLACE(REGEXP_REPLACE(causale,'^PAGAMENTO (POS|ONLINE) ',''),' [0-9]{6} [0-9]+/[0-9]+ CARTA \*[0-9]+$',''))) AS merchant_key FROM raw_tx) r
  LEFT JOIN LATERAL SNAPSHOT(input => TABLE merchant_cache, on_time => DESCRIPTOR($rowtime), load_completed_idle_timeout => INTERVAL '1' MINUTE) AS m
  ON r.merchant_key = m.merchant_key
  WHERE m.merchant_key IS NULL
) t
JOIN grounding_response s
  ON t.merchant_key = JSON_VALUE(s.val,'$.id')
 AND JSON_VALUE(s.val,'$.type') = 'gemini' AND JSON_VALUE(s.val,'$.status') = 'ERROR';

END;
