-- External-table lookups are asynchronous: run them as a streaming INSERT, then read the result from probe.
INSERT INTO probe
SELECT CONCAT('PLACES | ', CAST(s.search_results AS STRING))
FROM (VALUES ('Esselunga Milano')) AS t(k),
LATERAL TABLE(KEY_SEARCH_AGG(places_search, DESCRIPTOR(textQuery), t.k)) AS s;
