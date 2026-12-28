#!/usr/bin/env bash
# Loads the Terraform outputs into environment variables. Source it: . scripts/env.sh
# Secrets stay in memory (environment) and are never written to a tracked file.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tf() { terraform -chdir="$ROOT/terraform" output -raw "$1"; }
export ORG_ID=$(tf organization_id)
export ENV_ID=$(tf environment_id)
export ENV_NAME=$(tf environment_name)
export CLUSTER_ID=$(tf cluster_id)
export CLUSTER_NAME=$(tf cluster_name)
export BOOTSTRAP=$(tf bootstrap_endpoint)
export SR_URL=$(tf schema_registry_url)
export POOL_ID=$(tf compute_pool_id)
export FLINK_URL=$(tf flink_rest_endpoint)
export RAW_TOPIC=$(tf raw_topic)
export KAFKA_KEY=$(tf kafka_api_key)
export KAFKA_SECRET=$(tf kafka_api_secret)
export FLINK_KEY=$(tf flink_api_key)
export FLINK_SECRET=$(tf flink_api_secret)
export SA_ID=$(tf service_account_id)
