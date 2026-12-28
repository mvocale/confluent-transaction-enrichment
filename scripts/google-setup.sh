#!/usr/bin/env bash
# Optional: creates the Vertex AI Search data store (Terraform) and loads the synthetic merchants.
# Requires: gcloud auth login, a project where you can enable APIs. Usage: scripts/google-setup.sh <project-id>
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT=${1:?usage: google-setup.sh <project-id>}
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
terraform -chdir="$ROOT/google/terraform" init -input=false >/dev/null
terraform -chdir="$ROOT/google/terraform" apply -auto-approve -var "project_id=$PROJECT"
DS=$(terraform -chdir="$ROOT/google/terraform" output -raw data_store_id)
TOKEN=$(gcloud auth print-access-token)
BODY=$(python3 -c "import json;print(json.dumps({'inlineSource':{'documents':json.load(open('$ROOT/google/merchants.json'))},'reconciliationMode':'INCREMENTAL'}))")
curl -sS -X POST -H "Authorization: Bearer $TOKEN" -H "X-Goog-User-Project: $PROJECT" -H "Content-Type: application/json" \
  "https://discoveryengine.googleapis.com/v1/projects/$PROJECT/locations/global/collections/default_collection/dataStores/$DS/branches/0/documents:import" \
  -d "$BODY" | head -c 400; echo
echo "Documents are indexed in a few minutes."
