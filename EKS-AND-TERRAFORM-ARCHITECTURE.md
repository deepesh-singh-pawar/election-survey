# EKS + Terraform — architecture and interview runbook

This is the **single** document for deploying the full stack to **Amazon EKS** in a **production-like** way: **VPC → EKS + managed nodes → [Docker Hub](https://hub.docker.com) images → ALB (Ingress) → Nginx+React / Express → RDS** (this branch is **cloud-only**; there is no local **Kind** path in-repo). Container images use Docker Hub user **`devopsbatch23012025`** (`devopsbatch23012025/election-survey-backend` and `...-frontend`); ECR is **not** used in Terraform. **CI/CD, DevSecOps, and GitOps (GitHub Actions → Argo):** see **`docs/CICD-DEVSECOPS-GITOPS-CONFIGURATION.md`**.

---

## 1. High-level architecture

```mermaid
flowchart LR
  subgraph internet [Internet]
    U[User browser]
  end
  subgraph aws [AWS account]
    ALB[ALB - AWS LBC]
    subgraph eks [EKS cluster]
      ING[Ingress class alb]
      FE[frontend Pod - Nginx]
      BE[backend Pod - API]
    end
    DH[Docker Hub]
    RDS[(RDS PostgreSQL - private)]
    U --> ALB --> ING --> FE
    FE -->|"/api" proxy| BE
    BE -->|5432| RDS
    DH -.->|pull| FE
    DH -.->|pull| BE
  end
```

**Data flow:** `Internet → ALB (DNS) → Service/Ingress (target-type: ip) → Pod IPs → Nginx (static) → /api to backend service → Express → TCP 5432 to RDS endpoint` (in **private** subnets, allowed by security group from **EKS node** SG to **RDS** SG).

---

## 2. What Terraform creates (`terraform/`)

| Resource | Role |
|----------|------|
| **VPC** (public + private + NAT) | EKS nodes and RDS live in **private** subnets; NAT for pulls/outbound |
| **EKS** + **managed node group** | Workloads; **IRSA** enabled for AWS Load Balancer Controller |
| **Images** | Built locally / CI, pushed to **Docker Hub** (`devopsbatch23012025/...`); not created by Terraform |
| **RDS PostgreSQL** | `db.t3.*` (adjust); **not** publicly accessible; SG **ingress 5432** from **EKS node security group** |

**Not** in Terraform (by design; install after cluster is up): **AWS Load Balancer Controller** (Helm), and the **app** release (`helm upgrade`). That keeps the module small and easy to read in an interview. You can wrap LBC in Terraform + Helm later if you want a single `apply` story.

**State and lock (recommended for teams / shared work):** The main module is configured to use a **remote backend**: **`terraform.tfstate` in S3** and a **DynamoDB** table for **state locking** (concurrent `apply` safety). **One-time:** create the bucket and lock table with **`terraform/bootstrap/`** (local state in that folder). Then copy **`terraform/backend.hcl.example`** to **`terraform/backend.hcl`**, set bucket name and table name, and run **`terraform init -backend-config=backend.hcl`** in **`terraform/`** (add **`-migrate-state`** if you already had a local state file). To use **local** state only in a throwaway run: **`terraform init -backend=false`**. Never commit **`*.tfstate`**, `backend.hcl` (it is in `.gitignore`), or `terraform/terraform.tfvars`.

---

## 3. Prerequisites

- [AWS CLI](https://aws.amazon.com/cli/) configured (`aws configure` or SSO), account with limits for EKS, VPC, RDS, ELB.
- [Docker Hub](https://hub.docker.com) account / access token to **push** images (user in this repo: `devopsbatch23012025`).
- [Terraform](https://www.terraform.io/) `>= 1.5.0`, [kubectl](https://kubernetes.io/docs/tasks/tools/), [Helm](https://helm.sh/docs/) v3 or v4.
- `helm template` for this chart requires a DB password: `--set auth.password=...` (or set `auth.existingSecret`).

**Cost (interview):** EKS has **hourly** control plane cost. NAT, nodes, ALB, and RDS add more. “Free” **RDS/EC2** free tier is account/region specific—do not assume. Tear down with `terraform destroy` when done.

---

## 4. Terraform: commands

**Remote state (S3) + state lock (DynamoDB) — first time**

```bash
cd terraform/bootstrap
cp terraform.tfvars.example terraform.tfvars   # set state_bucket_name (globally unique)
terraform init
terraform apply
# Copy ../backend.hcl.example → ../backend.hcl with the bucket and dynamodb table from output
cd ..
terraform init -backend-config=backend.hcl
```

**If you are already on local state in `terraform/` and are switching to S3:** the same `init` command will offer to **migrate** state, or you can pass **`-migrate-state`**.

**Plan / apply the stack**

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # optional
# With remote backend (after init -backend-config=...):
terraform plan
terraform apply
# Local state only, no S3 yet:
# terraform init -backend=false
```

**Useful outputs:**

| Output | Use |
|--------|-----|
| `configure_kubectl` | `aws eks update-kubeconfig --region ... --name ...` |
| `rds_address`, `rds_port`, `rds_master_password` (sensitive) | Helm / Kubernetes Secret for `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD` |

**RDS password** is in state and in `terraform output` (sensitive). For production, prefer **AWS Secrets Manager** and **External Secrets** or a sealed bootstrap; for interviews, **do not** paste the password in Git.

---

## 5. Docker Hub: build and push

Images are **`devopsbatch23012025/election-survey-backend:latest`** and **`devopsbatch23012025/election-survey-frontend:latest`** (override user with env **`DOCKERHUB_USER`** if you fork).

1. **Log in** to Docker Hub as **`devopsbatch23012025`**: create an [access token](https://docs.docker.com/security/for-developers/access-tokens/) and run  
   `echo "$DOCKERHUB_TOKEN" | docker login -u devopsbatch23012025 --password-stdin`  
   or `docker login -u devopsbatch23012025` (interactive). The first **push** usually **creates** the repositories `election-survey-backend` and `election-survey-frontend` if they do not exist yet.
2. From the **repo root**, run **`scripts/eks-helm-deploy.sh`** or **`scripts/eks-helm-deploy.ps1`**: they **build**, **tag**, **push** to those repos, then **`helm upgrade`** with RDS **host** and **password** from Terraform output.

EKS nodes pull from the **public internet** (via NAT) by default, so **public** Docker Hub repos work without `imagePullSecrets`. For **private** repos, create a [docker-registry Secret](https://kubernetes.io/docs/tasks/configure-pod-container/pull-image-private-registry/) and set `imagePullSecrets` in `values.yaml`.

---

## 6. EKS: kubeconfig and AWS Load Balancer Controller

**Kubeconfig**

```bash
aws eks update-kubeconfig --region <region> --name <cluster_name>
kubectl get nodes
```

**LBC (required for `ingress.class: alb`)**

- Install the **cluster add-ons** the EKS module may not pull for you: ensure **AWS VPC CNI**, **CoreDNS**, **kube-proxy** (usually present).
- Install the **AWS Load Balancer Controller** with **IRSA** (the cluster has OIDC; follow the [official chart guide](https://kubernetes-sigs.github.io/aws-load-balancer-controller) for your region and IAM policy). Typical pattern: `helm repo add eks https://aws.github.io/eks-charts` and `helm install` with the right `clusterName`, `region`, and **service account** with IAM role.
- An **IngressClass** named `alb` is created by the controller (chart option); your Helm `ingress.className: alb` must match.

**Verify the ingress class** before installing the app:

```bash
kubectl get ingressclass
```

---

## 7. Helm: app install (RDS + EKS values)

1. Edit `helm/election-survey/values.yaml` (or a **private** overlay file) with:
   - `backend.dbHost` = `terraform output -raw rds_address`
   - `backend.corsOrigins` = your **ALB** URL (or custom domain) so the browser is allowed; include `https://` if you terminate TLS on ALB
   - `image.repository` / `tag` for **Docker Hub** (defaults: `devopsbatch23012025/election-survey-*`) or use `scripts/eks-helm-deploy.*` (build, push, helm)
   - `ingress.host` — optional: your public hostname (see section 8), or **empty** for ALB default rule
2. **Password:** never commit real passwords. Set `auth.password` to the **same** as RDS **master** password, or use `auth.existingSecret` and create a Secret with `DB_NAME`, `DB_USER`, `DB_PASSWORD` (and match RDS user/database).

**Install or upgrade**

```bash
cd helm/election-survey
helm upgrade --install election-survey . -n election-survey --create-namespace \
  -f values.yaml \
  --set auth.password="$(terraform output -raw rds_master_password -chdir=../../terraform)" \
  --set backend.dbHost="$(terraform output -raw rds_address -chdir=../../terraform)"
# Image repos default in values.yaml to devopsbatch23012025/...; push to Docker Hub first.
```

Or from the **repository root**: `scripts/eks-helm-deploy.sh` / `scripts/eks-helm-deploy.ps1` — they **log in to Docker Hub** (use **`DOCKERHUB_TOKEN`** or interactive `docker login`), **build/push** `devopsbatch23012025/election-survey-*`, set RDS **password** and **host**, and run **Helm**. Set **`backend.corsOrigins`** and optional **`ingress.host`** after you know the **ALB** URL.

**CORS** must list the **origin the browser uses** (ALB `http://` DNS or your domain with `https://` if applicable).

**Backend** creates the **survey** table on startup (Express init) against **RDS**; the schema in `db/init.sql` is a human-readable reference, not applied by a chart hook.

---

## 8. Public URL and a “free” name

- After `Ingress` is **Ready**, the **ALB** DNS is shown on the Ingress (e.g. `kubectl get ing -n election-survey` → **ADDRESS**), or in **EC2 → Load Balancers**.
- You can use that **hostname** as-is: `http://<alb-dns>`.
- **Custom (free) DNS:** At **Duck DNS** (or similar), create a **CNAME** from `yourname.duckdns.org` to the **ALB** DNS name. **HTTPS:** Either use the ALB with **ACM** in the same region and add annotations on the Ingress (`certificate-arn`, `listen-ports` — see `values.yaml` / example comments), or use **Cloudflare** in front of the ALB (different setup). **Route53** + **ACM** is the standard AWS-native approach if you own a domain.

**Ingress host field:** If you set `ingress.host` to your **CNAME** only, the ALB still works if **Host** header matches; for a catch-all, leave `host` empty in values (chart renders `rules` without a host) and access via **ALB DNS** first, then add **CNAME** to the same ALB.

---

## 9. Interview talking points (short)

- **Why private subnets for nodes and DB?** Reduce attack surface; RDS is not on the public internet; nodes pull images through NAT.
- **Why a separate security group for RDS?** Least privilege: only **EKS node SG** on **5432**, not the whole VPC CIDR.
- **Why not Postgres in the cluster?** **RDS** gives managed backups, patching, and a clear network boundary from EKS to the database tier.
- **Why Nginx in front?** Single entry from the ALB, static assets, `/api` proxy to the **ClusterIP** backend.
- **IRSA:** LBC and other operators use **short-lived** AWS creds, not long-lived keys in pods.
- **Destroy:** `terraform destroy` (and delete ALB/leftovers if any manual resources were created).

---

## 10. File map (EKS path)

| Path | Purpose |
|------|--------|
| `terraform/*` | VPC, EKS, RDS, outputs (S3 + DynamoDB state: `terraform/bootstrap/`) — **no** ECR |
| `helm/election-survey/values.yaml` | Defaults: RDS host, Docker Hub `devopsbatch23012025/...`, ALB **Ingress** |
| `helm/election-survey/templates/ingress.yaml` | ALB Ingress, `target-type: ip` |
| `HELM-DETAILS-AND-FLOWS.md` | Helm chart layout and `values` reference |

---

## 11. Troubleshooting (quick)

| Symptom | Check |
|--------|--------|
| `Pending` / no **ADDRESS** on Ingress | LBC **not** installed, wrong `ingressClassName`, or IAM/ IRSA for LBC |
| `403` / default backend | `ingress.host` mismatch; try empty host; check ALB **target** health (target group → pods) |
| DB connection refused | RDS SG, wrong **security group** rule, wrong **password** in Secret, wrong **subnet** (RDS not in private route) |
| Image pull errors | Image exists on **Docker Hub**; for **private** repos, add `imagePullSecrets`; cluster needs **NAT** to reach docker.io |

This document is the intended **one-stop** read for an **interview** walkthrough of the **EKS + Terraform** side of the repo.
