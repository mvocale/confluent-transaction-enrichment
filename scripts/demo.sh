#!/usr/bin/env bash
# Runs the whole scenario against the environment created by Terraform and prints what it finds.
# Usage: scripts/demo.sh [count=60]
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/scripts/env.sh"
F="$ROOT/scripts/flink.py"; SQL="$ROOT/sql"
N=${1:-60}; T=$(date +%H%M%S)
step() { printf '\n== %s\n' "$*"; }
q() { python3 "$F" run "$SQL/$1" --prop sql.snapshot.mode=now --results ${2:-50} --name "q-$T-$RANDOM" --timeout 240 | grep -v '^statement'; }

step "1. Produce $N transactions with jr"
"$ROOT/scripts/produce.sh" "$N" 20

step "2. Ingest: plain JSON -> typed raw_tx (Avro, Schema Registry)"
python3 "$F" run "$SQL/10-ingest.sql" --name "ingest-$T" --wait

step "3. Enrichment with managed Gemini (AI_COMPLETE) -> enriched_tx"
python3 "$F" run "$SQL/20-enrich-ai.sql" --name "enrich-ai-$T" --wait

step "4. Merchant cache: one Gemini call per distinct merchant -> merchant_cache (compacted topic)"
python3 "$F" run "$SQL/30-cache-fill.sql" --name "cache-fill-$T" --wait

step "5. DLQ: prompts that make Gemini answer with something other than JSON"
python3 "$F" run "$SQL/40-ai-out.sql" --name "ai-out-$T" --wait
python3 "$F" run "$SQL/41-dlq-routing.sql" --name "dlq-$T" --wait
echo "(waiting 90 s for the statements to process the topic)"; sleep 90

step "6. Cache lookup with the snapshot join (waits 1-3 min for the load phase)"
python3 "$F" run "$SQL/31-enrich-snapshot.sql" --name "snapshot-join-$T" --wait
echo "(waiting 200 s)"; sleep 200

step "7. Results (bounded snapshot queries)"
cat > "$(dirname "$0")/.q.sql" <<'Q'
Q
for spec in \
 "enriched rows|SELECT COUNT(*) FROM enriched_tx" \
 "merchants in cache|SELECT COUNT(*) FROM merchant_cache" \
 "snapshot join: HIT vs MISS|SELECT SPLIT_INDEX(val,' | ',2) AS outcome, COUNT(*) FROM probe WHERE val LIKE 'SNAP |%' GROUP BY SPLIT_INDEX(val,' | ',2)" \
 "DLQ rows|SELECT COUNT(*) FROM dlq_tx" \
 "DLQ sample|SELECT transaction_id, error_code, SUBSTRING(ai_raw,1,60) FROM dlq_tx" ; do
  echo "-- ${spec%%|*}"
  printf '%s' "${spec#*|}" > "$ROOT/scripts/.q.sql"
  python3 "$F" run "$ROOT/scripts/.q.sql" --prop sql.snapshot.mode=now --results 6 --name "r-$T-$RANDOM" --timeout 240 | grep -v '^statement'
done
rm -f "$ROOT/scripts/.q.sql"

step "8. Replay from a timestamp (here: the last 30 minutes)"
export REPLAY_FROM_MS=$(( ($(date +%s) - 1800) * 1000 ))
python3 "$F" run "$SQL/60-replay.sql" --name "replay-$T" --wait
echo
echo "Statements are still running: stop them with scripts/stop-all.sh"
