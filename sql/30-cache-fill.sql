-- Fills the merchant cache: one Gemini call per distinct normalized merchant key.
INSERT INTO merchant_cache
SELECT merchant_key, JSON_VALUE(j,'$.merchant'), JSON_VALUE(j,'$.categoria'), JSON_VALUE(j,'$.citta')
FROM (
  SELECT d.merchant_key, REGEXP_EXTRACT(a.`response`,'\{[^}]*\}',0) AS j
  FROM (
    SELECT merchant_key, causale FROM (
      SELECT UPPER(TRIM(REGEXP_REPLACE(REGEXP_REPLACE(causale,'^PAGAMENTO (POS|ONLINE) ',''),' [0-9]{6} [0-9]+/[0-9]+ CARTA \*[0-9]+$',''))) AS merchant_key, causale,
             ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(REGEXP_REPLACE(REGEXP_REPLACE(causale,'^PAGAMENTO (POS|ONLINE) ',''),' [0-9]{6} [0-9]+/[0-9]+ CARTA \*[0-9]+$',''))) ORDER BY booking_ts ASC) AS rn
      FROM raw_tx) WHERE rn = 1
  ) d,
  LATERAL TABLE(AI_COMPLETE(`system.google.gemini-3.5-flash`,
    CONCAT('Estrai dalla causale bancaria un JSON con le chiavi merchant, categoria (una tra: supermercato, ristorazione, carburante, farmacia, shopping, altro) e citta. Rispondi solo con il JSON su una riga, senza altro testo. Causale: ', d.causale))) AS a
);
