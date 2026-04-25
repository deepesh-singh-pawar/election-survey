# Election Survey (EKS + GitOps)

Full-stack survey app: **React** (Nginx), **Express**, **PostgreSQL on RDS**, on **AWS EKS** with an **ALB**. Images: **Docker Hub** `devopsbatch23012025/election-survey-*`.

## Quick links

| Topic | Document |
|--------|----------|
| **CI/CD, DevSecOps, GitHub secrets, Argo sync** | [`docs/CICD-DEVSECOPS-GITOPS-CONFIGURATION.md`](docs/CICD-DEVSECOPS-GITOPS-CONFIGURATION.md) |
| **AWS (Terraform, EKS, RDS, LBC, Docker Hub push)** | [`EKS-AND-TERRAFORM-ARCHITECTURE.md`](EKS-AND-TERRAFORM-ARCHITECTURE.md) |
| **Argo CD (UI, password, Application)** | [`ARGO-CD-SETUP-AND-ACCESS.md`](ARGO-CD-SETUP-AND-ACCESS.md) |
| **Helm chart** | [`HELM-DETAILS-AND-FLOWS.md`](HELM-DETAILS-AND-FLOWS.md) |
| **App behaviour** | [`ARCHITECTURE.md`](ARCHITECTURE.md) |
| **Step-by-step: laptop + AWS + Git + Argo** | [`docs/STEP-BY-STEP-STACK-RUNBOOK.md`](docs/STEP-BY-STEP-STACK-RUNBOOK.md) |

## GitOps layout

- **CI:** `.github/workflows/ci-devsecops.yml` — security (CodeQL, Semgrep, Gitleaks, Trivy, tests, `npm audit`, dependency review) **then** on `main` only: build, Trivy on images, **push to Docker Hub**, commit `helm/election-survey/values-cd-image.yaml` (the cluster never gets an image that skipped CI).
- **DAST (manual):** `.github/workflows/dast-owasp-zap.yml` — OWASP ZAP against a live URL.
- **CD (in-cluster):** **Argo CD** — pulls Git and the **same** image tags CI published; no second Docker build in GitHub Actions.
- **Argo CD Application:** [`gitops/argocd/election-survey-app.yaml`](gitops/argocd/election-survey-app.yaml)

**Flow:** merge to `main` → **CI** gates + push images + update Git image tags → **Argo** syncs → **EKS** rolls pods and pulls from Docker Hub.

## Manual deploy (without Argo)

`scripts/eks-helm-deploy.sh` / `.ps1` — still supported for bootstrap; see `EKS-AND-TERRAFORM-ARCHITECTURE.md`.

## GitHub secrets (release to Hub + Git)

- **`DOCKERHUB_TOKEN`** — required for CI `release-secure` on `main` to push images.

See the **CICD** doc for the full checklist (branch protection, token push to `main`, etc.).
