#!/bin/bash
# =============================================================================
# deploy.sh — Deploy Docmost to grail namespace on weya-main GKE cluster
# Target: https://grail.weya.live
# Cluster: weya-main (asia-south1) in project avid-airway-434415-n6
# =============================================================================

set -euo pipefail

# ── Colors ────────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

log()  { echo -e "${GREEN}[✓] $*${NC}"; }
info() { echo -e "${CYAN}[→] $*${NC}"; }
warn() { echo -e "${YELLOW}[!] $*${NC}"; }
err()  { echo -e "${RED}[✗] $*${NC}" >&2; exit 1; }

# ── Config ────────────────────────────────────────────────────────────────────
PROJECT_ID="avid-airway-434415-n6"
CLUSTER_NAME="weya-main"
CLUSTER_REGION="asia-south1"
NAMESPACE="grail"
GCS_BUCKET="docmost-grail-storage"
GCS_BUCKET_REGION="asia-south1"
GCS_SA_NAME="docmost-gcs-sa"
GCS_SA_EMAIL="${GCS_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"

# ── Credentials (override with PGHOST PGPASSWORD etc. in the environment) ───────
# Default DB: external Postgres (grail). Catalog and role both `postgres`, SSL required.
# Optional: DOCMOST_PG_SCHEMA=docmost when tables live in schema docmost (search_path docmost,public).
# KYSELY_MIGRATION_SCHEMA (default public) sets ConfigMap DATABASE_SCHEMA for newer images (Kysely migrationTableSchema).
# Older images: if migration history is only in public.kysely_migration, run once:
#   kubectl apply -f "${SCRIPT_DIR}/job-sync-kysely-docmost-from-public.yaml" && kubectl wait --for=condition=complete job/docmost-sync-kysely-from-public -n "${NAMESPACE}" --timeout=120s
# Cloud SQL public IP (other project OK). Authorized networks: GKE NAT IP for weya-main, not Cloud SQL "outgoing IP".
PGHOST="${PGHOST:?set PGHOST (Postgres host)}"
PGPORT="${PGPORT:-5432}"
PGUSER="${PGUSER:-postgres}"
PGPASSWORD="${PGPASSWORD:?set PGPASSWORD}"
PG_DATABASE="${PG_DATABASE:-docmost}"
# Default docmost when unset; use DOCMOST_PG_SCHEMA= ./deploy.sh to disable (search_path / DATABASE_SCHEMA patch).
if [ "${DOCMOST_PG_SCHEMA-DEFAULT_UNSET}" = "DEFAULT_UNSET" ]; then
  DOCMOST_PG_SCHEMA=""
fi
KYSELY_MIGRATION_SCHEMA="${KYSELY_MIGRATION_SCHEMA:-public}"
# After first deploy with schema docmost on an older image, run job-sync-kysely-docmost-from-public once if needed.
APPLY_KYSELY_SYNC_JOB="${APPLY_KYSELY_SYNC_JOB:-false}"
# Set SKIP_EPHEMERAL_REDIS=1 when using external REDIS_URL (e.g. Memorystore) and omit in-cluster Redis.
SKIP_EPHEMERAL_REDIS="${SKIP_EPHEMERAL_REDIS:-0}"
# One-shot: run PK/FK repair against Postgres from this machine (requires psql on PATH). Drops all docmost FKs
# briefly — scale docmost to 0 first on a live cluster. Prefer ./repair-docmost-schema-direct.sh for DB-only runs.
APPLY_DOCMOST_SCHEMA_REPAIR="${APPLY_DOCMOST_SCHEMA_REPAIR:-false}"

command -v python3 >/dev/null 2>&1 || err "python3 is required to build DATABASE_URL"
export PGHOST PGPORT PGUSER PGPASSWORD PG_DATABASE DOCMOST_PG_SCHEMA
DATABASE_URL="$(python3 <<'PY'
import os
import urllib.parse

host = os.environ["PGHOST"]
port = os.environ["PGPORT"]
user = urllib.parse.quote(os.environ["PGUSER"], safe="")
password = urllib.parse.quote(os.environ["PGPASSWORD"], safe="")
database = os.environ["PG_DATABASE"]
schema = (os.environ.get("DOCMOST_PG_SCHEMA") or "").strip()
if schema:
    opts = f"-csearch_path={schema},public"
    query = urllib.parse.urlencode({"sslmode": "require", "options": opts})
else:
    query = urllib.parse.urlencode({"sslmode": "require"})
print(f"postgresql://{user}:{password}@{host}:{port}/{database}?{query}")
PY
)"
# In-cluster ephemeral Redis: kubectl apply -f "${SCRIPT_DIR}/redis-ephemeral.yaml"
# Managed Redis (TLS): use rediss://... Override for any external broker.
REDIS_URL="${REDIS_URL:-redis://redis:6379}"
SMTP_USERNAME="${SMTP_USERNAME:?set SMTP_USERNAME}"
SMTP_PASSWORD="${SMTP_PASSWORD:?set SMTP_PASSWORD}"

echo ""
echo -e "${CYAN}╔══════════════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║   Docmost → grail.weya.live  (GKE Deployment)        ║${NC}"
echo -e "${CYAN}╚══════════════════════════════════════════════════════╝${NC}"
echo ""

# ── Step 1: GCP Project + Cluster credentials ─────────────────────────────────
info "Setting GCP project: ${PROJECT_ID}"
gcloud config set project "${PROJECT_ID}" --quiet

# Enable required APIs
gcloud services enable container.googleapis.com containerregistry.googleapis.com --quiet

info "Getting credentials for cluster: ${CLUSTER_NAME}"
gcloud container clusters get-credentials "${CLUSTER_NAME}" \
  --region="${CLUSTER_REGION}" \
  --project="${PROJECT_ID}" --quiet

log "Cluster context set"

# ── Step 2: GCS Bucket ────────────────────────────────────────────────────────
info "Checking GCS bucket: gs://${GCS_BUCKET}"
if gsutil ls -b "gs://${GCS_BUCKET}" &>/dev/null; then
  warn "Bucket gs://${GCS_BUCKET} already exists — skipping creation"
else
  info "Creating GCS bucket: gs://${GCS_BUCKET}"
  gcloud storage buckets create "gs://${GCS_BUCKET}" \
    --project="${PROJECT_ID}" \
    --location="${GCS_BUCKET_REGION}" \
    --uniform-bucket-level-access --quiet
  log "Bucket created"
fi

# ── Step 3: GCS Service Account ───────────────────────────────────────────────
info "Checking service account: ${GCS_SA_EMAIL}"
if gcloud iam service-accounts describe "${GCS_SA_EMAIL}" --project="${PROJECT_ID}" &>/dev/null; then
  warn "Service account already exists — skipping creation"
else
  info "Creating service account: ${GCS_SA_NAME}"
  gcloud iam service-accounts create "${GCS_SA_NAME}" \
    --project="${PROJECT_ID}" \
    --display-name="Docmost GCS Storage (grail)" --quiet
  log "Service account created"
fi

info "Granting storage.objectAdmin on bucket to service account (waiting for SA propagation)..."
for i in {1..10}; do
  if gcloud storage buckets add-iam-policy-binding "gs://${GCS_BUCKET}" \
    --member="serviceAccount:${GCS_SA_EMAIL}" \
    --role="roles/storage.objectAdmin" --quiet 2>/dev/null; then
    log "IAM binding applied"
    break
  fi
  warn "SA not yet visible to IAM (attempt ${i}/10) — waiting 5s..."
  sleep 5
  if [[ $i -eq 10 ]]; then
    err "Failed to apply IAM binding after 10 attempts"
  fi
done

# ── Step 4: GCS HMAC Keys (S3 interop) ───────────────────────────────────────
HMAC_KEY_FILE="${SCRIPT_DIR}/.gcs-hmac-key"

if [[ -f "${HMAC_KEY_FILE}" ]]; then
  warn "HMAC key file found at ${HMAC_KEY_FILE} — reusing"
  GCS_HMAC_KEY_ID=$(grep "^ACCESS_ID=" "${HMAC_KEY_FILE}" | cut -d= -f2)
  GCS_HMAC_SECRET=$(grep "^SECRET=" "${HMAC_KEY_FILE}" | cut -d= -f2)
else
  info "Creating HMAC key for GCS S3 interop..."
  HMAC_OUTPUT=$(gcloud storage hmac create "${GCS_SA_EMAIL}" \
    --project="${PROJECT_ID}" \
    --format="value(metadata.accessId,secret)" 2>&1)

  GCS_HMAC_KEY_ID=$(echo "${HMAC_OUTPUT}" | awk 'NR==1{print $1}')
  GCS_HMAC_SECRET=$(echo "${HMAC_OUTPUT}"  | awk 'NR==1{print $2}')

  # Persist so re-runs don't create duplicate keys
  cat > "${HMAC_KEY_FILE}" <<EOF
ACCESS_ID=${GCS_HMAC_KEY_ID}
SECRET=${GCS_HMAC_SECRET}
EOF
  chmod 600 "${HMAC_KEY_FILE}"
  log "HMAC key created and saved to ${HMAC_KEY_FILE}"
fi

# ── Step 5: Generate APP_SECRET (stable across deploys) ───────────────────────
APP_SECRET_FILE="${SCRIPT_DIR}/.app-secret"

if [[ -f "${APP_SECRET_FILE}" ]]; then
  warn "APP_SECRET found at ${APP_SECRET_FILE} — reusing (do NOT change after first login)"
  APP_SECRET=$(cat "${APP_SECRET_FILE}")
else
  info "Generating APP_SECRET..."
  APP_SECRET=$(openssl rand -hex 32)
  echo "${APP_SECRET}" > "${APP_SECRET_FILE}"
  chmod 600 "${APP_SECRET_FILE}"
  log "APP_SECRET generated and saved"
fi

# Note: Local Docker build step removed as requested. Using pull policy in Kubernetes.

# ── Step 6: Kubernetes Namespace ──────────────────────────────────────────────
info "Applying namespace: ${NAMESPACE}"
kubectl apply -f "${SCRIPT_DIR}/namespace.yaml"
kubectl wait --for=jsonpath='{.status.phase}'=Active \
  "namespace/${NAMESPACE}" --timeout=30s
log "Namespace ready"

# ── Step 6b: Create ServiceAccount ─────────────────────────────────────────────
info "Creating ServiceAccount: docmost-app"
kubectl create serviceaccount docmost-app --namespace="${NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -
log "ServiceAccount created"

# ── Step 6c: Ephemeral Redis (same namespace; REDIS_URL default redis://redis:6379) ──
if [[ "${SKIP_EPHEMERAL_REDIS}" != "1" ]]; then
  info "Applying ephemeral Redis (${SCRIPT_DIR}/redis-ephemeral.yaml)"
  kubectl apply -f "${SCRIPT_DIR}/redis-ephemeral.yaml"
  kubectl rollout status deployment/redis -n "${NAMESPACE}" --timeout=120s
  log "Redis ready"
else
  warn "SKIP_EPHEMERAL_REDIS=1 — not applying redis-ephemeral.yaml (use external REDIS_URL)"
fi

# ── Step 7: Create/Update k8s Secret ─────────────────────────────────────────
info "Creating/updating docmost-secrets in namespace ${NAMESPACE}"
kubectl create secret generic docmost-secrets \
  --namespace="${NAMESPACE}" \
  --from-literal=DATABASE_URL="${DATABASE_URL}" \
  --from-literal=REDIS_URL="${REDIS_URL}" \
  --from-literal=APP_SECRET="${APP_SECRET}" \
  --from-literal=AWS_S3_ACCESS_KEY_ID="${GCS_HMAC_KEY_ID}" \
  --from-literal=AWS_S3_SECRET_ACCESS_KEY="${GCS_HMAC_SECRET}" \
  --from-literal=SMTP_USERNAME="${SMTP_USERNAME}" \
  --from-literal=SMTP_PASSWORD="${SMTP_PASSWORD}" \
  --dry-run=client -o yaml | kubectl apply -f -
log "Secrets applied"
# If DATABASE_URL uses a dedicated DB name (e.g. docmost) and that catalog is missing, create it once:
#   kubectl apply -f "${SCRIPT_DIR}/job-create-docmost-database.yaml"

# ── Step 7b: Optional PK/FK repair (direct to Postgres from this machine) ───
if [[ "${APPLY_DOCMOST_SCHEMA_REPAIR}" == "true" ]]; then
  [[ -n "${DOCMOST_PG_SCHEMA:-}" ]] || err "APPLY_DOCMOST_SCHEMA_REPAIR needs DOCMOST_PG_SCHEMA (e.g. docmost)"
  command -v psql >/dev/null 2>&1 || err "APPLY_DOCMOST_SCHEMA_REPAIR needs psql on PATH (e.g. brew install libpq)"
  warn "APPLY_DOCMOST_SCHEMA_REPAIR: drops/recreates all FKs in ${DOCMOST_PG_SCHEMA}. Scale deployment/docmost to 0 on live traffic first."
  export DATABASE_URL DOCMOST_PG_SCHEMA
  python3 "${SCRIPT_DIR}/repair-docmost-schema.py" || err "Schema repair failed"
  log "Schema repair finished (direct DB)"
fi

# ── Step 8: ConfigMap ─────────────────────────────────────────────────────────
info "Applying ConfigMap"
kubectl apply -f "${SCRIPT_DIR}/configmap.yaml"
if [[ -n "${DOCMOST_PG_SCHEMA}" ]]; then
  kubectl patch configmap docmost-config -n "${NAMESPACE}" --type merge \
    -p "{\"data\":{\"DATABASE_SCHEMA\":\"${KYSELY_MIGRATION_SCHEMA}\"}}"
  log "ConfigMap DATABASE_SCHEMA (Kysely kysely_migration in ${KYSELY_MIGRATION_SCHEMA})"
else
  kubectl patch configmap docmost-config -n "${NAMESPACE}" --type merge \
    -p '{"data":{"DATABASE_SCHEMA":""}}' 2>/dev/null || true
fi
log "ConfigMap applied"

# ── Step 9: Deployment + Service ──────────────────────────────────────────────
info "Applying Deployment and Service"
kubectl apply -f "${SCRIPT_DIR}/deployment.yaml"
kubectl apply -f "${SCRIPT_DIR}/service.yaml"
log "Deployment and Service applied"

# ── Step 10: Ingress ──────────────────────────────────────────────────────────
info "Applying Ingress"
kubectl apply -f "${SCRIPT_DIR}/ingress.yaml"
log "Ingress applied"

# ── Step 11: Wait for rollout ─────────────────────────────────────────────────
info "Waiting for Docmost rollout (timeout: 5m)..."
kubectl rollout status deployment/docmost -n "${NAMESPACE}" --timeout=300s
log "Rollout complete"

# ── Step 11b: Optional Kysely sync (public → docmost) for older server images ──
if [[ "${APPLY_KYSELY_SYNC_JOB}" == "true" ]] && [[ -n "${DOCMOST_PG_SCHEMA}" ]]; then
  info "Applying job-sync-kysely-docmost-from-public (APPLY_KYSELY_SYNC_JOB=true)"
  kubectl delete job docmost-sync-kysely-from-public -n "${NAMESPACE}" --ignore-not-found --wait=false 2>/dev/null || true
  kubectl apply -f "${SCRIPT_DIR}/job-sync-kysely-docmost-from-public.yaml"
  kubectl wait --for=condition=complete "job/docmost-sync-kysely-from-public" -n "${NAMESPACE}" --timeout=120s
  kubectl logs "job/docmost-sync-kysely-from-public" -n "${NAMESPACE}" --tail=20
  kubectl rollout restart deployment/docmost -n "${NAMESPACE}"
  kubectl rollout status deployment/docmost -n "${NAMESPACE}" --timeout=300s
  log "Kysely sync job finished and deployment restarted"
fi

# ── Step 12: Summary ──────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}╔══════════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║              🚀  Deployment Complete!                ║${NC}"
echo -e "${GREEN}╚══════════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${CYAN}Pod status:${NC}"
kubectl get pods -n "${NAMESPACE}" -l app=docmost
echo ""
echo -e "${CYAN}Certificate status:${NC}"
kubectl get certificate -n "${NAMESPACE}" 2>/dev/null || true
echo ""
echo -e "${YELLOW}╔══════════════════════════════════════════════════════╗${NC}"
echo -e "${YELLOW}║  ACTION REQUIRED: Add DNS Record                     ║${NC}"
echo -e "${YELLOW}╠══════════════════════════════════════════════════════╣${NC}"
echo -e "${YELLOW}║  Type:  A                                             ║${NC}"
echo -e "${YELLOW}║  Name:  grail.weya.live                              ║${NC}"

# Try to get Ingress external IP
INGRESS_IP=$(kubectl get ingress docmost-ingress -n "${NAMESPACE}" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' || echo "PENDING")
echo -e "${YELLOW}║  Value: ${INGRESS_IP}                                 ║${NC}"
echo -e "${YELLOW}╚══════════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "Once DNS propagates, verify at: ${CYAN}https://grail.weya.live/api/health/live${NC}"
echo ""
echo -e "${CYAN}Useful commands:${NC}"
echo "  kubectl get pods -n ${NAMESPACE}            # pod status"
echo "  kubectl logs -f deployment/docmost -n ${NAMESPACE}  # live logs"
echo "  kubectl get certificate -n ${NAMESPACE}     # TLS cert status"
echo "  kubectl describe ingress docmost-ingress -n ${NAMESPACE}"
echo "  ${SCRIPT_DIR}/validate-docmost-schema-and-restart.sh --validate-only"
echo "  APPLY_KYSELY_SYNC_JOB=true ./deploy.sh   # re-run sync job + restart (older images)"
echo "  APPLY_DOCMOST_SCHEMA_REPAIR=true ./deploy.sh   # PK/FK repair via psql (needs libpq); scale app down first"
echo "  ${SCRIPT_DIR}/repair-docmost-schema-direct.sh   # same repair, DB only (no kubectl apply)"
