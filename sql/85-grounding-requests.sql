-- Flink asks the grounding service (Cloud Run) for Places and Vertex AI Search lookups, through a topic.
INSERT INTO grounding_request
SELECT JSON_OBJECT('id' VALUE id, 'type' VALUE type, 'query' VALUE q)
FROM (VALUES
  ('r1','places','Esselunga Milano'),
  ('r2','search','esselunga'),
  ('r3','search','bar centrale'),
  ('r4','places','Farmacia San Marco Firenze'),
  ('r5','gemini','PAGAMENTO POS ESSELUNGA MILANO 112233 4455/66 CARTA *1234'),
  ('r6','gemini','PAGAMENTO POS ENI STATION ROMA 221133 7788/12 CARTA *9876')
) AS t(id, type, q);
