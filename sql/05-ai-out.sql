CREATE TABLE ai_out (
  transaction_id STRING, causale STRING, resp STRING, j STRING
) DISTRIBUTED BY (transaction_id) INTO 3 BUCKETS
WITH ('changelog.mode'='append','value.format'='avro-registry');
