# Build, push to Docker Hub, and helm upgrade. Terraform is used for RDS (and EKS) outputs only.
# Default Docker Hub user: devopsbatch23012025 — override with $env:DOCKERHUB_USER = "other"
# Set $env:DOCKERHUB_TOKEN to a Hub access token, or run: docker login -u devopsbatch23012025
param(
  [string] $HelmValues = "helm\election-survey\values.yaml",
  [string] $TerraformDir = "terraform",
  [string] $Release = "election-survey",
  [string] $Namespace = "election-survey",
  [string] $DockerHubUser = $(if ($env:DOCKERHUB_USER) { $env:DOCKERHUB_USER } else { "devopsbatch23012025" }),
  [switch] $SkipBuild
)

$ErrorActionPreference = "Stop"
$OldDir = Get-Location
$root = (Resolve-Path (Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) "..")).Path
Set-Location $root

$tf = Join-Path $root $TerraformDir
$valuesPath = if ([System.IO.Path]::IsPathRooted($HelmValues)) { $HelmValues } else { Join-Path $root $HelmValues }
if (-not (Test-Path $valuesPath)) { throw "Helm values not found: $valuesPath" }

$beImg = "$DockerHubUser/election-survey-backend"
$feImg = "$DockerHubUser/election-survey-frontend"
$rdsHost = (terraform -chdir=$tf output -raw rds_address)
$rdsPass = (terraform -chdir=$tf output -raw rds_master_password)

if ($env:DOCKERHUB_TOKEN) {
  $env:DOCKERHUB_TOKEN | docker login -u $DockerHubUser --password-stdin
} else {
  Write-Host "Tip: set env DOCKERHUB_TOKEN, or run: docker login -u $DockerHubUser"
}

Write-Host "Docker Hub user: $DockerHubUser  Images: $beImg, $feImg  RDS: $rdsHost"

if (-not $SkipBuild) {
  docker build -t img-be:local -f (Join-Path $root "backend\Dockerfile") (Join-Path $root "backend")
  docker build -t img-fe:local -f (Join-Path $root "frontend\Dockerfile") (Join-Path $root "frontend")
  docker tag "img-be:local" "${beImg}:latest"
  docker tag "img-fe:local" "${feImg}:latest"
  docker push "${beImg}:latest"
  docker push "${feImg}:latest"
}

$chart = Join-Path $root "helm\election-survey"
helm upgrade --install $Release $chart -n $Namespace --create-namespace `
  -f $valuesPath `
  --set "auth.password=$rdsPass" `
  --set "backend.dbHost=$rdsHost" `
  --set "backend.image.repository=$beImg" --set "backend.image.tag=latest" --set "backend.image.pullPolicy=IfNotPresent" `
  --set "frontend.image.repository=$feImg" --set "frontend.image.tag=latest" --set "frontend.image.pullPolicy=IfNotPresent"

Write-Host "kubectl get ingress -n $Namespace. Install LBC; IngressClass name = alb. See EKS-AND-TERRAFORM-ARCHITECTURE.md."
Set-Location $OldDir
