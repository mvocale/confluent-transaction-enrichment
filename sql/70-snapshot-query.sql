-- Bounded read of the current content (run with --prop sql.snapshot.mode=now).
SELECT merchant_key, merchant, category, city FROM merchant_cache;
