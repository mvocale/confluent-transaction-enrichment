INSERT INTO probe
SELECT CONCAT('VSEARCH | ', CAST(s.search_results AS STRING))
FROM (VALUES ('esselunga')) AS t(k),
LATERAL TABLE(KEY_SEARCH_AGG(vsearch, DESCRIPTOR(query), t.k)) AS s;
