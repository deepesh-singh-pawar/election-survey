#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
CHART="${ROOT}/helm/election-survey"
RELEASE="${HELM_RELEASE:-election-survey}"
NAMESPACE="${HELM_NAMESPACE:-election-survey}"
CLUSTER="${KIND_CLUSTER_NAME:-election-survey}"
PWD_DB="${1:-${HELM_DB_PASSWORD:-}}"

if [[ -z "$PWD_DB" ]]; then
  echo "Set DB password: $0 'your-password'  or  export HELM_DB_PASSWORD=..." >&2
  exit 1
fi

command -v helm kind docker kubectl >/dev/null

echo "Building images..."
docker build -t election-survey-backend:local -f "${ROOT}/backend/Dockerfile" "${ROOT}/backend"
docker build -t election-survey-frontend:local -f "${ROOT}/frontend/Dockerfile" "${ROOT}/frontend" --build-arg VITE_API_BASE=

echo "Loading into kind cluster ${CLUSTER}..."
kind load docker-image election-survey-backend:local --name "${CLUSTER}"
kind load docker-image election-survey-frontend:local --name "${CLUSTER}"

helm upgrade --install "${RELEASE}" "${CHART}" -n "${NAMESPACE}" --create-namespace \
  --set "auth.password=${PWD_DB}"

echo "Done. helm get notes ${RELEASE} -n ${NAMESPACE}"
