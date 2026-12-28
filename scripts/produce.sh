#!/usr/bin/env bash
# Produces synthetic bank transactions into the raw topic with jr (https://jrnd.io).
# Usage: scripts/produce.sh [count=300] [per_second=10]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/scripts/env.sh"
COUNT=${1:-300}; RATE=${2:-10}
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT; chmod 700 "$TMP"
cat > "$TMP/kafka.properties" <<EOF
bootstrap.servers=$BOOTSTRAP
security.protocol=SASL_SSL
sasl.mechanisms=PLAIN
sasl.username=$KAFKA_KEY
sasl.password=$KAFKA_SECRET
EOF
echo '{"global":{"kafkaConfig":"'"$TMP"'/kafka.properties"}}' > "$TMP/jrconfig.json"
cd "$TMP"
jr template run --embedded "$(cat "$ROOT/producer/tx.json.tmpl")" \
  --output kafka --topic "$RAW_TOPIC" --num 1 --frequency "$(python3 -c "print(f'{1000//$RATE}ms')")" \
  --duration "$(python3 -c "print(f'{$COUNT//$RATE}s')")" --kafkaConfig "$TMP/kafka.properties" --jr_user_dir "$TMP" 2>&1 | tail -3
echo "produced ~$COUNT messages on $RAW_TOPIC"
