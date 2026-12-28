CREATE TABLE dlq_tx (
  transaction_id STRING, causale STRING, error_code STRING, ai_raw STRING, failed_at TIMESTAMP_LTZ(3)
) DISTRIBUTED BY (transaction_id) INTO 3 BUCKETS
WITH ('changelog.mode'='append','value.format'='avro-registry');
