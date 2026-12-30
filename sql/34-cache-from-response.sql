-- Writes the grounding answers into the merchant cache (compacted topic): the next run finds them as HIT.
INSERT INTO merchant_cache
SELECT JSON_VALUE(val,'$.id'), JSON_VALUE(val,'$.merchant'), JSON_VALUE(val,'$.category'), JSON_VALUE(val,'$.city')
FROM grounding_response
WHERE JSON_VALUE(val,'$.type') = 'gemini' AND JSON_VALUE(val,'$.status') = 'OK';
