# Build images, load into Kind, install/upgrade the Helm release.
# From repo root:
#   .\scripts\helm-install.ps1 -Password 'your-secure-db-password'
# or: $env:HELM_DB_PASSWORD = '...' ; .\scripts\helm-install.ps1
param(
  [string]$Password = "",
  [string]$Release = "election-survey",
  [string]$Namespace = "election-survey",
  [string]$Cluster = "election-survey"
)
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $Root

$Chart = Join-Path $Root "helm\election-survey"

if (-not (Get-Command helm -ErrorAction SilentlyContinue)) { throw "helm is not in PATH" }
if (-not (Get-Command kind -ErrorAction SilentlyContinue)) { throw "kind is not in PATH" }
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { throw "docker is not in PATH" }

$p = $Password
if (-not $p -and $env:HELM_DB_PASSWORD) { $p = $env:HELM_DB_PASSWORD }
if (-not $p) { throw "Set database password: -Password '...' or env HELM_DB_PASSWORD" }

Write-Host "Building images..."
docker build -t election-survey-backend:local -f "$Root\backend\Dockerfile" "$Root\backend"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
docker build -t election-survey-frontend:local -f "$Root\frontend\Dockerfile" "$Root\frontend" --build-arg VITE_API_BASE=
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Loading into kind cluster '$Cluster'..."
kind load docker-image election-survey-backend:local --name $Cluster
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
kind load docker-image election-survey-frontend:local --name $Cluster
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& helm upgrade --install $Release $Chart -n $Namespace --create-namespace --set "auth.password=$p"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Done. Notes: helm get notes $Release -n $Namespace"
