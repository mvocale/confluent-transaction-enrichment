CREATE TABLE raw_tx (
  account_id STRING, transaction_id STRING, booking_ts TIMESTAMP_LTZ(3), amount INT,
  currency STRING, channel STRING, causale STRING,
  WATERMARK FOR booking_ts AS booking_ts - INTERVAL '5' SECOND
) DISTRIBUTED BY (account_id) INTO 3 BUCKETS
WITH ('changelog.mode'='append','value.format'='avro-registry');
