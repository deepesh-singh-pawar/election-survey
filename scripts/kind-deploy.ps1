# Deploy election-survey to a Kind cluster with local images and persistent Postgres on the host.
# Prereq: kind cluster created with: kind create cluster --config k8s/kind-config.yaml
#         (from repo root; creates .kind-data/postgres/ on the laptop for DB files)
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $Root

$ClusterName = "election-survey"
$Namespace = "election-survey"
$SecretFile = Join-Path $Root "k8s\secrets.env"
$ExampleFile = Join-Path $Root "k8s\12-secrets.env.example"

if (-not (Test-Path $SecretFile)) {
  if (Test-Path $ExampleFile) {
    Copy-Item $ExampleFile $SecretFile
    Write-Host "Created k8s/secrets.env from example. Edit it (especially DB_PASSWORD) then re-run this script."
    exit 1
  } else { throw "Missing $ExampleFile" }
}

Write-Host "Building images..."
docker build -t election-survey-backend:local -f "$Root\backend\Dockerfile" "$Root\backend"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
docker build -t election-survey-frontend:local -f "$Root\frontend\Dockerfile" "$Root\frontend" --build-arg VITE_API_BASE=
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Loading images into kind cluster '$ClusterName'..."
kind load docker-image election-survey-backend:local --name $ClusterName
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
kind load docker-image election-survey-frontend:local --name $ClusterName
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Applying manifests..."
kubectl apply -f "$Root\k8s\00-namespace.yaml"
kubectl apply -f "$Root\k8s\10-postgres-pv-pvc.yaml"
kubectl apply -f "$Root\k8s\11-configmap-init.sql.yaml"
$SecretResolved = (Resolve-Path -LiteralPath $SecretFile).Path
kubectl -n $Namespace create secret generic election-survey-secrets --from-env-file=$SecretResolved --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f "$Root\k8s\20-postgres.yaml"
kubectl apply -f "$Root\k8s\30-backend.yaml"
kubectl apply -f "$Root\k8s\40-frontend.yaml"

Write-Host "Waiting for rollout..."
kubectl rollout status deployment/postgres -n $Namespace --timeout=180s
kubectl rollout status deployment/backend -n $Namespace --timeout=120s
kubectl rollout status deployment/frontend -n $Namespace --timeout=120s

Write-Host ""
Write-Host "Done. Open: http://localhost:30081"
Write-Host "Postgres data is stored under: $Root\.kind-data\postgres\ (on this machine; mapped into the kind node)."
