#!/usr/bin/env bash
# Build, push to Docker Hub, and helm upgrade. Uses Terraform for RDS only.
# Default Docker Hub user: devopsbatch23012025 (override with DOCKERHUB_USER).
# Auth: set DOCKERHUB_TOKEN to a Hub access token, or run: docker login -u devopsbatch23012025
# Run from repository root.
set -euo pipefail
TERRAFORM_DIR="${1:-./terraform}"
VALUES_FILE="${2:-./helm/election-survey/values.yaml}"
RELEASE="${3:-election-survey}"
NS="${4:-election-survey}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DOCKERHUB_USER="${DOCKERHUB_USER:-devopsbatch23012025}"
BE_IMG="${DOCKERHUB_USER}/election-survey-backend"
FE_IMG="${DOCKERHUB_USER}/election-survey-frontend"

RDS_ADDR="$(terraform -chdir="$TERRAFORM_DIR" output -raw rds_address)"
RDS_PASS="$(terraform -chdir="$TERRAFORM_DIR" output -raw rds_master_password)"

if [[ -n "${DOCKERHUB_TOKEN:-}" ]]; then
  echo "$DOCKERHUB_TOKEN" | docker login -u "$DOCKERHUB_USER" --password-stdin
else
  echo "Tip: export DOCKERHUB_TOKEN for non-interactive login, or run: docker login -u $DOCKERHUB_USER"
fi

docker build -t img-be:local -f "$ROOT/backend/Dockerfile" "$ROOT/backend"
docker build -t img-fe:local -f "$ROOT/frontend/Dockerfile" "$ROOT/frontend"
docker tag img-be:local "${BE_IMG}:latest"
docker tag img-fe:local "${FE_IMG}:latest"
docker push "${BE_IMG}:latest"
docker push "${FE_IMG}:latest"

helm upgrade --install "$RELEASE" "$ROOT/helm/election-survey" -n "$NS" --create-namespace \
  -f "$VALUES_FILE" \
  --set "auth.password=${RDS_PASS}" \
  --set "backend.dbHost=${RDS_ADDR}" \
  --set "backend.image.repository=${BE_IMG}" --set "backend.image.tag=latest" --set "backend.image.pullPolicy=IfNotPresent" \
  --set "frontend.image.repository=${FE_IMG}" --set "frontend.image.tag=latest" --set "frontend.image.pullPolicy=IfNotPresent"
echo "Done. kubectl get ingress -n $NS  (LBC + IngressClass 'alb'). Set backend.corsOrigins for your ALB URL."
