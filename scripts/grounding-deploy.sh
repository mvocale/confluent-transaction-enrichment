#!/usr/bin/env bash
# Builds the grounding service with Cloud Build and deploys it on Cloud Run (Terraform).
# Needs the Confluent environment from terraform/ (for the Kafka endpoint and credentials) and gcloud login.
# Usage: scripts/grounding-deploy.sh <project-id> [region=europe-west8]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT=${1:?usage: grounding-deploy.sh <project-id> [region]}; REGION=${2:-europe-west8}
. "$ROOT/scripts/env.sh"
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
export TF_VAR_project_id=$PROJECT TF_VAR_region=$REGION TF_VAR_kafka_bootstrap=$BOOTSTRAP \
       TF_VAR_kafka_api_key=$KAFKA_KEY TF_VAR_kafka_api_secret=$KAFKA_SECRET
TF="terraform -chdir=$ROOT/google/terraform"
$TF init -input=false >/dev/null
$TF apply -auto-approve -input=false -target=google_artifact_registry_repository.images -target=google_project_service.apis >/dev/null
REPO=$($TF output -raw image_repository)
IMAGE="$REPO/grounding-service:$(date +%Y%m%d%H%M%S)"
gcloud builds submit "$ROOT/grounding-service" --project "$PROJECT" --tag "$IMAGE" --quiet
TF_VAR_image=$IMAGE $TF apply -auto-approve -input=false
echo "Deployed $IMAGE"
