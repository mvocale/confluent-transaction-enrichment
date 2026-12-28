CREATE TABLE vsearch (
  query STRING,
  results ARRAY<ROW<id STRING, document ROW<structData ROW<merchant STRING, categoria STRING, mcc STRING>>>>
) WITH (
  'connector'='rest','rest.connection'='rest_vsearch','rest.method'='POST',
  'rest.path'='v1/projects/${GCP_PROJECT_NUMBER}/locations/global/collections/default_collection/dataStores/${DATA_STORE_ID}/servingConfigs/default_search:search',
  'rest.headers'='{"X-Goog-User-Project":"${GCP_PROJECT}"}'
);
