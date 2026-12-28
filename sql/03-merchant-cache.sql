CREATE TABLE merchant_cache (
  merchant_key STRING, merchant STRING, category STRING, city STRING,
  PRIMARY KEY (merchant_key) NOT ENFORCED
) DISTRIBUTED BY (merchant_key) INTO 3 BUCKETS
WITH ('changelog.mode'='upsert','value.format'='avro-registry','key.format'='avro-registry','kafka.cleanup-policy'='compact');
