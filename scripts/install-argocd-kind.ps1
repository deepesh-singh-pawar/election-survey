# Install Argo CD into the current cluster (e.g. Kind) and show how to get the admin password.
# Argo version pin — update the URL if you need a specific release.
$ErrorActionPreference = "Stop"
$ArgoVersion = "v2.12.3"
$InstallUrl = "https://raw.githubusercontent.com/argoproj/argo-cd/$ArgoVersion/manifests/install.yaml"

Write-Host "Applying Argo CD $ArgoVersion to cluster..."
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd -f $InstallUrl
if ($LASTEXITCODE -ne 0) { throw "Argo CD install failed" }

Write-Host "Waiting for argocd-server to exist..."
kubectl -n argocd rollout status deployment/argocd-server --timeout=300s
if ($LASTEXITCODE -ne 0) { throw "argocd-server not ready" }

Write-Host ""
Write-Host "=== Initial admin password (read below) ==="
# PowerShell: decode argocd initial admin secret
try {
  $b64 = kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>$null
  if ($b64) {
    $p = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($b64))
    Write-Host $p
  } else {
    Write-Host "(Secret 'argocd-initial-admin-secret' missing — already deleted after password change, or not created yet. Wait 1–2m and re-run: kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}')"
  }
} catch { Write-Host "Could not decode; use kubectl in ARGO-CD-SETUP-AND-ACCESS.md" }
Write-Host ""
Write-Host "Next: start UI with port-forward (separate window):"
Write-Host "  kubectl -n argocd port-forward svc/argocd-server 8080:443"
Write-Host "  Open: https://localhost:8080  (user: admin)"
Write-Host "See: ARGO-CD-SETUP-AND-ACCESS.md"
