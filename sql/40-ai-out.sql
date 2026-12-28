-- Step 1 of the DLQ test: every causale containing BAR gets a prompt that makes Gemini answer with a poem, not JSON.
INSERT INTO ai_out
SELECT r.transaction_id, r.causale, a.`response`, REGEXP_EXTRACT(a.`response`,'\{[^}]*\}',0)
FROM raw_tx r,
LATERAL TABLE(AI_COMPLETE(`system.google.gemini-3.5-flash`,
  CONCAT(CASE WHEN r.causale LIKE '%BAR%'
              THEN 'Scrivi una breve poesia su questa causale, senza JSON. '
              ELSE 'Estrai dalla causale un JSON con le chiavi merchant, categoria e citta. Rispondi solo con il JSON su una riga. ' END,
         'Causale: ', r.causale))) AS a;
