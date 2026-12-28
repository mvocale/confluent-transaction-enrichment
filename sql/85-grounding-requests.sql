-- Flink asks the grounding service (Cloud Run) for Places and Vertex AI Search lookups, through a topic.
INSERT INTO grounding_request
SELECT JSON_OBJECT('id' VALUE id, 'type' VALUE type, 'query' VALUE q)
FROM (VALUES
  ('r1','places','Esselunga Milano'),
  ('r2','search','esselunga'),
  ('r3','search','bar centrale'),
  ('r4','places','Farmacia San Marco Firenze')
) AS t(id, type, q);
