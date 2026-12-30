-- Joins the answers back to the requests.
INSERT INTO probe
SELECT CONCAT_WS(' | ', 'GROUND', JSON_VALUE(r.val,'$.id'), JSON_VALUE(s.val,'$.status'), JSON_VALUE(s.val,'$.type'),
                 COALESCE(JSON_VALUE(s.val,'$.name'), JSON_VALUE(s.val,'$.merchant'), JSON_VALUE(s.val,'$.error')),
                 JSON_VALUE(s.val,'$.tokens_in'), JSON_VALUE(s.val,'$.tokens_out'))
FROM grounding_request r JOIN grounding_response s ON JSON_VALUE(r.val,'$.id') = JSON_VALUE(s.val,'$.id');
