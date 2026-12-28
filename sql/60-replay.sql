-- Replay of historical messages from a timestamp. ${REPLAY_FROM_MS} is substituted by scripts/flink.py.
INSERT INTO probe
SELECT CONCAT_WS(' | ', 'REPLAY', transaction_id, causale)
FROM raw_tx /*+ OPTIONS('scan.startup.mode'='timestamp','scan.startup.timestamp-millis'='${REPLAY_FROM_MS}') */;
