#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CLUSTER_NAME="${KIND_CLUSTER_NAME:-election-survey}"
NAMESPACE="election-survey"
SECRET_FILE="${ROOT}/k8s/secrets.env"
EXAMPLE_FILE="${ROOT}/k8s/12-secrets.env.example"

if [[ ! -f "${SECRET_FILE}" ]]; then
  if [[ -f "${EXAMPLE_FILE}" ]]; then
    cp "${EXAMPLE_FILE}" "${SECRET_FILE}"
    echo "Created k8s/secrets.env from example. Edit it (especially DB_PASSWORD) then re-run."
    exit 1
  else
    echo "Missing ${EXAMPLE_FILE}" >&2
    exit 1
  fi
fi

echo "Building images..."
docker build -t election-survey-backend:local -f "${ROOT}/backend/Dockerfile" "${ROOT}/backend"
docker build -t election-survey-frontend:local -f "${ROOT}/frontend/Dockerfile" "${ROOT}/frontend" --build-arg VITE_API_BASE=

echo "Loading images into kind cluster '${CLUSTER_NAME}'..."
kind load docker-image election-survey-backend:local --name "${CLUSTER_NAME}"
kind load docker-image election-survey-frontend:local --name "${CLUSTER_NAME}"

echo "Applying manifests..."
kubectl apply -f "${ROOT}/k8s/00-namespace.yaml"
kubectl apply -f "${ROOT}/k8s/10-postgres-pv-pvc.yaml"
kubectl apply -f "${ROOT}/k8s/11-configmap-init.sql.yaml"
kubectl -n "${NAMESPACE}" create secret generic election-survey-secrets --from-env-file="${SECRET_FILE}" --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f "${ROOT}/k8s/20-postgres.yaml"
kubectl apply -f "${ROOT}/k8s/30-backend.yaml"
kubectl apply -f "${ROOT}/k8s/40-frontend.yaml"

echo "Waiting for rollout..."
kubectl rollout status deployment/postgres -n "${NAMESPACE}" --timeout=180s
kubectl rollout status deployment/backend -n "${NAMESPACE}" --timeout=120s
kubectl rollout status deployment/frontend -n "${NAMESPACE}" --timeout=120s

echo ""
echo "Done. Open: http://localhost:30081"
echo "Postgres data: ${ROOT}/.kind-data/postgres/ (host) via kind extraMounts + PV"
