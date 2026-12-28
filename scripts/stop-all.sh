#!/usr/bin/env bash
# Stops (and deletes) every running Flink statement of the environment. Run it before 'terraform destroy'.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/scripts/env.sh"
BASE="$FLINK_URL/sql/v1/organizations/$ORG_ID/environments/$ENV_ID/statements"
curl -s -u "$FLINK_KEY:$FLINK_SECRET" "$BASE?page_size=100" |
  python3 -c "import sys,json;[print(s['name']) for s in json.load(sys.stdin).get('data',[]) if s['status']['phase'] in ('RUNNING','PENDING') and not s['name'].startswith('tx-enrichment-ddl')]" |
while read -r n; do
  echo "stopping $n"; python3 "$ROOT/scripts/flink.py" stop "$n" >/dev/null
done
