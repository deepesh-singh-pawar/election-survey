# Helm — chart reference (EKS + RDS + ALB)

This repo targets **AWS EKS** with **RDS PostgreSQL**, **Docker Hub** images (`devopsbatch23012025/election-survey-backend` and `...-frontend`), and an **ALB** via the **AWS Load Balancer Controller** (Ingress `className: alb`). There is **no** in-cluster Postgres and no local **Kind** path.

| Doc | Role |
|-----|------|
| **`docs/CICD-DEVSECOPS-GITOPS-CONFIGURATION.md`** | **CI/CD**, DevSecOps, GitHub secrets, `values-cd-image`, Argo flow |
| **`EKS-AND-TERRAFORM-ARCHITECTURE.md`** | Terraform (VPC, EKS, RDS), Docker Hub push, LBC, CORS |
| **`ARCHITECTURE.md`** | App behaviour, API, data model |
| **`ARGO-CD-SETUP-AND-ACCESS.md`** | Argo install, UI, `values-argo-cd` + `values-cd-image` |

## Chart layout (`helm/election-survey/`)

| Path | Renders |
|------|---------|
| `templates/secret.yaml` | `DB_*` Secret when `auth.createSecret` and not `auth.existingSecret` |
| `templates/backend.yaml` | `backend` Service + Deployment, initContainer `wait-pg` (RDS), health `/api/health` |
| `templates/frontend.yaml` | `frontend` Service (ClusterIP) + Deployment (Nginx+React) |
| `templates/ingress.yaml` | If `ingress.enabled` — ALB, path `/` → `frontend:80` |
| `values.yaml` | Defaults: external DB, Docker Hub `devopsbatch23012025/...`, `ingress.enabled: true` |
| `values-argo-cd.yaml` | `auth.existingSecret` (no password in Git) for Argo |
| `values-cd-image.yaml` | **Image tags** (updated by **CD** workflow; merge last in Argo) |

## Important `values`

| Key | Notes |
|-----|--------|
| `auth.*` | `createSecret` + `password` (`--set`) or `existingSecret` (Argo) |
| `backend.dbHost` / `dbPort` | **RDS** endpoint and **5432** (from `terraform output`) |
| `backend.corsOrigins` | Must list your **public** origin (`https://` for ALB + domain or ACM) |
| `backend.image` / `frontend.image` | **Docker Hub** `user/repo` + tag; defaults use `devopsbatch23012025/...` |
| `waitForDb.image` | `postgres:16-alpine` (or similar) for `pg_isready` in init only |
| `ingress.*` | `className: alb` after LBC install; optional `host` and **ACM** annotations |
| `imagePullSecrets` | Only if Docker Hub repos are **private** |

## Commands

```bash
cd helm/election-survey
helm upgrade --install election-survey . -n election-survey --create-namespace \
  -f values.yaml \
  --set auth.password='...'
helm template . -f values.yaml --set auth.password=temp   # render check
```

Helm 3/4: **no Tiller**; release metadata is stored in the cluster.

## Request path (simplified)

**User → ALB (DNS) → Ingress → Service `frontend` → Nginx → `proxy_pass /api` → Service `backend` → RDS.**

## Interview pointers

- **Helm** templates **values** into plain Kubernetes YAML; the cluster never sees “Helm” as a runtime—only rendered objects.
- **State lock** for shared Terraform: S3 + DynamoDB (`terraform/bootstrap/`, `backend.hcl`).
