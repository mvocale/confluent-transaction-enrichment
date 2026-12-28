CREATE TABLE enriched_tx (
  account_id STRING, transaction_id STRING, booking_ts TIMESTAMP_LTZ(3), amount INT,
  channel STRING, causale STRING, merchant STRING, category STRING, city STRING, ai_raw STRING
) DISTRIBUTED BY (account_id) INTO 3 BUCKETS
WITH ('changelog.mode'='append','value.format'='avro-registry');
