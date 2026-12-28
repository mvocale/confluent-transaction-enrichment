-- Registered model, the alternative to AI_COMPLETE when you want control over timeouts, retries and parallelism.
CREATE MODEL mm_gemini
INPUT (prompt STRING) OUTPUT (response STRING)
WITH ('provider'='confluent','task'='text_generation','confluent.model'='google.gemini-3.5-flash');
