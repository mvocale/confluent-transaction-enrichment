INSERT INTO probe
SELECT CONCAT_WS(' | ', 'ML_PREDICT', r.transaction_id, p.response)
FROM raw_tx r,
LATERAL TABLE(ML_PREDICT('mm_gemini',
  CONCAT('Estrai dalla causale un JSON con le chiavi merchant, categoria e citta. Rispondi solo con il JSON su una riga. Causale: ', r.causale),
  MAP['async_enabled', true, 'client_timeout', 60, 'max_parallelism', 20, 'retry_count', 3])) AS p;
