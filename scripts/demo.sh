#!/usr/bin/env bash
# Runs the whole scenario against the environment created by Terraform and prints what it finds.
# Usage: scripts/demo.sh [count=60]
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/scripts/env.sh"
F="$ROOT/scripts/flink.py"; SQL="$ROOT/sql"
N=${1:-60}; T=$(date +%H%M%S)
step() { printf '\n== %s\n' "$*"; }
FAILS=0
# scalar "<sql>": runs a bounded snapshot query that returns one number and prints it (empty on failure)
scalar() {
  printf '%s' "$1" > "$ROOT/scripts/.s.sql"
  python3 "$F" run "$ROOT/scripts/.s.sql" --prop sql.snapshot.mode=now --results 3 --name "s-$T-$RANDOM" --timeout 240 \
    | grep -v '^statement' | grep -Eo '[0-9]+' | tail -1
  rm -f "$ROOT/scripts/.s.sql"
}
# check "<label>" "<actual>" "<minimum>" [exact]
check() {
  local ok=0
  if [ "${4:-}" = exact ]; then [ "${2:-x}" = "$3" ] && ok=1; else [ "${2:-0}" -ge "$3" ] 2>/dev/null && ok=1; fi
  if [ $ok = 1 ]; then echo "PASS  $1 = $2"; else echo "FAIL  $1 = ${2:-none} (expected ${4:+exactly }$3${4:-+})"; FAILS=$((FAILS+1)); fi
}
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
echo "(waiting 60 s for the replay to read the topic)"; sleep 60

step "9. Checks"
ENR=$(scalar "SELECT COUNT(*) FROM enriched_tx")
CACHE=$(scalar "SELECT COUNT(*) FROM merchant_cache")
HIT=$(scalar "SELECT COUNT(*) FROM probe WHERE val LIKE 'SNAP |%' AND SPLIT_INDEX(val,' | ',2)='HIT'")
MISS=$(scalar "SELECT COUNT(*) FROM probe WHERE val LIKE 'SNAP |%' AND SPLIT_INDEX(val,' | ',2)='MISS'")
DLQ=$(scalar "SELECT COUNT(*) FROM dlq_tx")
REP=$(scalar "SELECT COUNT(DISTINCT val) FROM probe WHERE val LIKE 'REPLAY |%'")
check "enriched rows" "$ENR" "$N"
check "merchants in cache" "$CACHE" 1
check "snapshot join HIT" "$HIT" 1
check "snapshot join MISS" "$MISS" 0 exact
check "DLQ rows" "$DLQ" 1
check "replayed distinct messages" "$REP" "$N"
echo
if [ "$FAILS" -eq 0 ]; then echo "All checks passed."; else echo "$FAILS check(s) failed."; fi
echo "Statements are still running: stop them with scripts/stop-all.sh"
exit "$FAILS"
