-- No PRIMARY KEY on purpose: Places does not echo the key in its answer.
CREATE TABLE places_search (
  textQuery STRING,
  places ARRAY<ROW<displayName ROW<`text` STRING>, formattedAddress STRING, types ARRAY<STRING>>>
) WITH (
  'connector'='rest','rest.connection'='rest_places','rest.method'='POST','rest.path'='v1/places:searchText',
  'rest.headers'='{"X-Goog-FieldMask":"places.displayName,places.formattedAddress,places.types","X-Goog-User-Project":"${GCP_PROJECT}"}'
);
