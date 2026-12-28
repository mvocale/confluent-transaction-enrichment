-- Step 2: invalid answers go to dlq_tx, valid ones to probe.
EXECUTE STATEMENT SET BEGIN
INSERT INTO dlq_tx
  SELECT transaction_id, causale, 'AI_INVALID_JSON', resp, CURRENT_TIMESTAMP
  FROM ai_out WHERE j IS NULL OR JSON_VALUE(j,'$.merchant') IS NULL;
INSERT INTO probe
  SELECT CONCAT_WS(' | ','OK', transaction_id, JSON_VALUE(j,'$.merchant'))
  FROM ai_out WHERE j IS NOT NULL AND JSON_VALUE(j,'$.merchant') IS NOT NULL;
END;
