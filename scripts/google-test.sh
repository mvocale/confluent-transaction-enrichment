#!/usr/bin/env bash
# Optional: calls Places and Vertex AI Search from Flink through REST external tables (KEY_SEARCH_AGG).
# Uses your own short-lived gcloud access token; the connections are dropped at the end.
# Usage: scripts/google-test.sh <project-id> [data-store-id]
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/scripts/env.sh"
export GCP_PROJECT=${1:?usage: google-test.sh <project-id> [data-store-id]}
export DATA_STORE_ID=${2:-tx-enrichment-merchants}
export GCP_PROJECT_NUMBER=$(gcloud projects describe "$GCP_PROJECT" --format='value(projectNumber)')
export GOOGLE_ACCESS_TOKEN=$(gcloud auth print-access-token)
F="$ROOT/scripts/flink.py"; G="$ROOT/google/sql"; T=$(date +%H%M%S)
cleanup() {
  echo "-- dropping the connections (they hold the token)"
  for s in "DROP TABLE IF EXISTS places_search" "DROP TABLE IF EXISTS vsearch" "DROP CONNECTION IF EXISTS rest_places" "DROP CONNECTION IF EXISTS rest_vsearch"; do
    printf '%s;' "$s" > "$ROOT/scripts/.q.sql"; python3 "$F" run "$ROOT/scripts/.q.sql" --name "drop-$RANDOM" --wait >/dev/null
  done
  rm -f "$ROOT/scripts/.q.sql"
}
trap cleanup EXIT
echo "== Places API (new) via REST external table"
python3 "$F" run "$G/90-places-connection.sql" --name "pc-$T" --wait
python3 "$F" run "$G/91-places-table.sql" --name "pt-$T" --wait
python3 "$F" run "$G/92-places-query.sql" --name "pq-$T" --wait --until-complete --timeout 180
sleep 15; PROBE_PREFIX=PLACES python3 "$F" run "$G/99-read-probe.sql" --name "pr-$T" --prop sql.snapshot.mode=now --results 3 --timeout 120
echo "== Vertex AI Search via REST external table"
python3 "$F" run "$G/93-search-connection.sql" --name "sc-$T" --wait
python3 "$F" run "$G/94-search-table.sql" --name "st-$T" --wait
python3 "$F" run "$G/95-search-query.sql" --name "sq-$T" --wait --until-complete --timeout 180
sleep 15; PROBE_PREFIX=VSEARCH python3 "$F" run "$G/99-read-probe.sql" --name "vr-$T" --prop sql.snapshot.mode=now --results 3 --timeout 120
