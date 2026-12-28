-- Types the plain JSON written by the producers into raw_tx.
INSERT INTO raw_tx
SELECT
  JSON_VALUE(CAST(val AS STRING),'$.account_id'),
  JSON_VALUE(CAST(val AS STRING),'$.transaction_id'),
  TO_TIMESTAMP_LTZ(UNIX_TIMESTAMP(REPLACE(REPLACE(JSON_VALUE(CAST(val AS STRING),'$.booking_ts'),'T',' '),'Z',''))*1000,3),
  CAST(JSON_VALUE(CAST(val AS STRING),'$.amount') AS INT),
  JSON_VALUE(CAST(val AS STRING),'$.currency'),
  JSON_VALUE(CAST(val AS STRING),'$.channel'),
  JSON_VALUE(CAST(val AS STRING),'$.causale')
FROM `raw-tx-json`;
