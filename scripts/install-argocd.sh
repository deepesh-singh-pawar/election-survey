#!/usr/bin/env bash
# Install Argo CD into the current cluster (e.g. EKS) and show the initial admin password.
set -euo pipefail
ARGO_VERSION="${ARGOCD_VERSION:-v2.12.3}"
URL="https://raw.githubusercontent.com/argoproj/argo-cd/${ARGO_VERSION}/manifests/install.yaml"
echo "Installing Argo CD ${ARGO_VERSION}..."
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd -f "${URL}"
kubectl -n argocd rollout status deployment/argocd-server --timeout=300s
echo ""
echo "=== Initial admin password ==="
if kubectl -n argocd get secret argocd-initial-admin-secret &>/dev/null; then
  kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
  echo ""
else
  echo "(Secret not ready yet; wait 1-2m and: kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
fi
echo ""
echo "Port-forward UI: kubectl -n argocd port-forward svc/argocd-server 8080:443"
echo "Open: https://localhost:8080  user: admin"
echo "Read: ARGO-CD-SETUP-AND-ACCESS.md"
