#!/usr/bin/env bash
# Sends requests from Flink through Kafka to the grounding service and reads the joined answers.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/scripts/env.sh"
F="$ROOT/scripts/flink.py"; SQL="$ROOT/sql"; T=$(date +%H%M%S)
python3 "$F" run "$SQL/86-grounding-join.sql" --name "ground-join-$T" --wait
python3 "$F" run "$SQL/85-grounding-requests.sql" --name "ground-req-$T" --wait --until-complete
echo "(waiting 60 s for the service to answer)"; sleep 60
PROBE_PREFIX=GROUND python3 "$F" run "$ROOT/google/sql/99-read-probe.sql" --name "ground-read-$T" --prop sql.snapshot.mode=now --results 10 --timeout 120 | grep -v '^statement'
