#!/usr/bin/env bash
set -euo pipefail

# Load local config if present (env vars already set in shell take precedence)
if [[ -f ".env.cloudrun" ]]; then
  set -a
  # shellcheck disable=SC1091
  source ".env.cloudrun"
  set +a
fi

# Required variables
: "${GCP_PROJECT_ID:=$(gcloud config get-value project 2>/dev/null)}"
: "${GCP_PROJECT_ID:?Set GCP_PROJECT_ID or run gcloud config set project <ID>}"
: "${ODOO_DB_HOST:?Set ODOO_DB_HOST (direct Neon host)}"
: "${ODOO_DB_USER:?Set ODOO_DB_USER}"
: "${ODOO_DB_NAME:?Set ODOO_DB_NAME}"

# Defaults
GCP_REGION="${GCP_REGION:-us-west1}"
CLOUDRUN_SERVICE="${CLOUDRUN_SERVICE:-odoo}"
GCS_BUCKET="${GCS_BUCKET:-${GCP_PROJECT_ID}-odoo-filestore}"
ODOO_IMAGE="${ODOO_IMAGE:-docker.io/library/odoo:19.0}"
ODOO_DB_PORT="${ODOO_DB_PORT:-5432}"
DB_PASS_SECRET="${DB_PASS_SECRET:-neon-db-pass}"

PROJECT_NUMBER="$(gcloud projects describe "${GCP_PROJECT_ID}" --format='value(projectNumber)')"
RUNTIME_SA="${PROJECT_NUMBER}-compute@developer.gserviceaccount.com"

echo "==> Project: ${GCP_PROJECT_ID} (${GCP_REGION})"
echo "==> Service: ${CLOUDRUN_SERVICE} | Image: ${ODOO_IMAGE}"

# 1. Verify Secret Manager secret exists (fail fast if not created yet)
if ! gcloud secrets describe "${DB_PASS_SECRET}" --project="${GCP_PROJECT_ID}" >/dev/null 2>&1; then
  echo "ERROR: Secret '${DB_PASS_SECRET}' not found in project '${GCP_PROJECT_ID}'." >&2
  echo "Create it first with:" >&2
  echo "  printf '%s' 'YOUR_PASSWORD' | gcloud secrets create ${DB_PASS_SECRET} --replication-policy=automatic --data-file=-" >&2
  exit 1
fi

# 2. Enable required APIs
gcloud services enable run.googleapis.com secretmanager.googleapis.com \
  --project="${GCP_PROJECT_ID}"

# 3. Create GCS filestore bucket if it doesn't already exist
if ! gcloud storage buckets describe "gs://${GCS_BUCKET}" --project="${GCP_PROJECT_ID}" >/dev/null 2>&1; then
  echo "==> Creating bucket gs://${GCS_BUCKET}"
  gcloud storage buckets create "gs://${GCS_BUCKET}" \
    --project="${GCP_PROJECT_ID}" \
    --location="${GCP_REGION}" \
    --default-storage-class=STANDARD \
    --uniform-bucket-level-access
fi

# 4. Ensure Cloud Run runtime service account has bucket + secret access
gcloud storage buckets add-iam-policy-binding "gs://${GCS_BUCKET}" \
  --member="serviceAccount:${RUNTIME_SA}" \
  --role="roles/storage.objectUser" >/dev/null

gcloud secrets add-iam-policy-binding "${DB_PASS_SECRET}" \
  --project="${GCP_PROJECT_ID}" \
  --member="serviceAccount:${RUNTIME_SA}" \
  --role="roles/secretmanager.secretAccessor" >/dev/null

# 5. Deploy Odoo to Cloud Run (PGPASSWORD injected from Secret Manager)
gcloud run deploy "${CLOUDRUN_SERVICE}" \
  --project="${GCP_PROJECT_ID}" \
  --image="${ODOO_IMAGE}" \
  --region="${GCP_REGION}" \
  --execution-environment=gen2 \
  --port=8069 \
  --memory=2Gi \
  --cpu=1 \
  --min-instances=0 \
  --max-instances=1 \
  --timeout=300 \
  --allow-unauthenticated \
  --set-env-vars="PGSSLMODE=require,PGCHANNELBINDING=require" \
  --set-secrets="PGPASSWORD=${DB_PASS_SECRET}:latest" \
  --add-volume="name=odoo-data,type=cloud-storage,bucket=${GCS_BUCKET},mount-options=uid=100;gid=101" \
  --add-volume-mount="volume=odoo-data,mount-path=/var/lib/odoo" \
  --command="odoo" \
  --args="--db_host=${ODOO_DB_HOST},--db_port=${ODOO_DB_PORT},--db_user=${ODOO_DB_USER},--database=${ODOO_DB_NAME},--db-filter=^${ODOO_DB_NAME}$,--no-database-list,--proxy-mode"

echo "==> Deployed URL:"
gcloud run services describe "${CLOUDRUN_SERVICE}" \
  --project="${GCP_PROJECT_ID}" \
  --region="${GCP_REGION}" \
  --format='value(status.url)'
