# Step-by-step: run this stack (laptop + AWS EKS + GitHub + Argo)

This guide walks through **what to do on your laptop** and, when you are ready, **the cloud and GitOps path** in order. It complements the deeper reference docs: [`ARCHITECTURE.md`](../ARCHITECTURE.md) (app behaviour), [`EKS-AND-TERRAFORM-ARCHITECTURE.md`](../EKS-AND-TERRAFORM-ARCHITECTURE.md) (AWS/Terraform/Helm), [`ARGO-CD-SETUP-AND-ACCESS.md`](../ARGO-CD-SETUP-AND-ACCESS.md) (Argo UI and Application), and [`CICD-DEVSECOPS-GITOPS-CONFIGURATION.md`](CICD-DEVSECOPS-GITOPS-CONFIGURATION.md) (GitHub Actions).

**Ports you will use locally:** `5173` (Vite), `5000` (API), `5432` (Postgres).

---

## Part 0 — Install on your laptop (one-time)

| Tool | Version / notes | Why |
|------|-----------------|-----|
| **Node.js** | 20 LTS (matches CI) | Run and test `backend` and `frontend` |
| **Git** | Current | Clone, commit, push |
| **npm** | Comes with Node | Install JS dependencies |
| **Docker Desktop** (or Docker Engine + CLI) | Current | Build images; **optional** local Postgres via container |
| **OpenSSH** (optional) | — | `git@github.com` clones |

**For the AWS EKS path only** (install when you get there, not required for pure local dev):

| Tool | Why |
|------|-----|
| [AWS CLI](https://aws.amazon.com/cli/) v2 | `aws configure` / SSO, `aws eks update-kubeconfig` |
| [Terraform](https://www.terraform.io/) `>= 1.5.0` | `terraform plan` / `apply` in `terraform/` |
| [kubectl](https://kubernetes.io/docs/tasks/tools/) | Talk to the cluster |
| [Helm](https://helm.sh/docs/) v3+ | `helm upgrade --install` for the app and LBC |

**Windows users:** WSL2 + Ubuntu is often simpler for Terraform, `bash`, and shell scripts. PowerShell also works: this repo has `*.ps1` for Argo and Helm deploy. Use **forward slashes** in docs where `bash` is shown, or run the same commands in **Git Bash** / WSL.

---

## Part 1 — Get the code

1. **Clone** the repository (replace with your fork or org URL if different):

   ```bash
   git clone https://github.com/<org-or-user>/election-survey.git
   cd election-survey
   ```

2. **(Optional) Fork** on GitHub if you will push and run CI in your own account; then set `origin` to your fork.

---

## Part 2 — Run the app on your laptop (no Kubernetes)

The app is **React (Vite)** + **Express** + **PostgreSQL**. The frontend dev server **proxies** `/api` to the backend ([`frontend/vite.config.js`](../frontend/vite.config.js)) so you use **one origin** in the browser (`http://localhost:5173`).

### 2.1 Start PostgreSQL locally

**Option A — Docker (recommended for a clean laptop DB)**

1. Create a one-off database container (adjust password and names if you like, but they must match `.env`):

   ```bash
   docker run -d --name election-survey-pg \
     -e POSTGRES_DB=election_survey \
     -e POSTGRES_USER=survey \
     -e POSTGRES_PASSWORD=change_me_strong \
     -p 5432:5432 \
     postgres:16-alpine
   ```

2. If port `5432` is already in use, change the left side of `-p` (e.g. `-p 5433:5432`) and set `DB_PORT=5433` in `.env`.

3. **Stop / remove** when you are done:

   ```bash
   docker stop election-survey-pg
   docker rm election-survey-pg
   ```

**Option B — Installed PostgreSQL**  
If Postgres is already installed, create a database and user with the same names you put in `.env` below.

**Option C — Use RDS only** (after Terraform)  
You *can* point the local API at the **RDS** endpoint, but the RDS security group must allow your **public IP** on 5432 (not the default in this project). The chart is designed for the API **inside the VPC** (EKS nodes) talking to RDS. For learning, use Option A.

### 2.2 Configure the API environment

1. **Dotenv** loads from the process **current working directory** — when you run `npm start` in `backend/`, the file is **`backend/.env`**. Copy the template and edit (from repo root or from `backend`):

   ```bash
   cp .env.example backend/.env
   # or: cd backend && cp ../.env.example .env
   ```

2. Edit **`backend/.env`**. Set at least:

   | Variable | Local example |
   |----------|----------------|
   | `DB_NAME` | `election_survey` |
   | `DB_USER` | `survey` |
   | `DB_PASSWORD` | Same as Postgres |
   | `DB_HOST` | `localhost` (default if omitted) |
   | `DB_PORT` | `5432` (default if omitted) |
   | `CORS_ORIGIN` (optional) | e.g. `http://localhost:5173` |

### 2.3 Install dependencies and start the API

1. In **`backend/`**:

   ```bash
   cd backend
   npm install
   npm test
   npm start
   ```

2. **Leave this terminal open.** The API listens on **port 5000** ([`PORT` in `index.js`](../backend/src/index.js)). Check health in another terminal: `curl http://localhost:5000/api/health` → JSON `{"status":"ok"}`.

3. For auto-reload during coding, you can use `npm run dev` (Node `--watch`) instead of `npm start`.

### 2.4 Start the UI (second terminal)

1. In **`frontend/`**:

   ```bash
   cd ../frontend
   npm install
   npm run dev
   ```

2. Open **`http://localhost:5173`** in a browser, complete the survey, and submit. The UI calls `/api/...` which the Vite proxy sends to `http://localhost:5000`.

3. If you change the API port, set **`VITE_API_BASE`** in `frontend/.env` or env file next to Vite, or the proxy default in [`vite.config.js`](../frontend/vite.config.js) (`VITE_API_BASE`).

### 2.5 What to run on the laptop (checklist, local only)

- [ ] Postgres running and reachable on `DB_HOST` / `DB_PORT`
- [ ] `backend/.env` with `DB_NAME`, `DB_USER`, `DB_PASSWORD` (see [`.env.example`](../.env.example))
- [ ] `cd backend && npm install && npm test && npm start`
- [ ] `cd frontend && npm install && npm run dev`
- [ ] Browser: `http://localhost:5173` and submit a survey
- [ ] (Optional) `cd backend && npm audit --audit-level=high` to match CI expectations

---

## Part 3 — Build and run the same app with Docker (laptop, no EKS)

This matches how images are built in CI: **context** is `backend/` or `frontend/`, not the monorepo root.

From the **repository root** (PowerShell uses `backend\Dockerfile` paths; Bash uses `backend/Dockerfile`):

```bash
# Backend
docker build -t my-backend:local -f backend/Dockerfile backend

# Frontend
docker build -t my-frontend:local -f frontend/Dockerfile frontend
```

Running **only** these images still requires a reachable Postgres. The Helm chart (used on EKS) wires the DB, Ingress, and Nginx; for a quick laptop-only test of containers, you would add `docker run` for Postgres, then run the backend with `--network` and the right `DB_*` env, and the frontend with port mapping. **Production-style testing** is the EKS path in Part 4. For a **one-command** EKS+RDS+Helm flow from your laptop, use **[`scripts/eks-helm-deploy.sh`](../scripts/eks-helm-deploy.sh)** or **[`scripts/eks-helm-deploy.ps1`](../scripts/eks-helm-deploy.ps1)** after Terraform outputs exist (Part 4).

---

## Part 4 — AWS: VPC, EKS, RDS (Terraform, from your laptop)

Do this when you are ready to spend on AWS (EKS control plane, NAT, nodes, ALB, RDS are **not** free by default in most accounts). Full detail: [`EKS-AND-TERRAFORM-ARCHITECTURE.md`](../EKS-AND-TERRAFORM-ARCHITECTURE.md).

### 4.1 Prereqs on the laptop

1. [AWS CLI](https://aws.amazon.com/cli/) installed and a profile: `aws configure` or [IAM Identity Center (SSO)](https://docs.aws.amazon.com/cli/latest/userguide/sso.html).
2. Verify: `aws sts get-caller-identity`.
3. Terraform, kubectl, Helm (see Part 0).

### 4.2 Remote state (recommended for teams)

1. `cd terraform/bootstrap` — use `terraform.tfvars.example` → `terraform.tfvars` with a **globally unique** S3 bucket name; `terraform init` then `terraform apply`.
2. Copy `../backend.hcl.example` to `../backend.hcl` with bucket and DynamoDB table.
3. `cd ..` (into `terraform/`) and: `terraform init -backend-config=backend.hcl`.

Solo or throwaway: in `terraform/`, `terraform init -backend=false` uses **local** state (do not commit `terraform.tfstate`).

### 4.3 Create the stack

1. `cd terraform` (or path you use for the module).
2. Copy `terraform.tfvars.example` → `terraform.tfvars` as needed; region, names, and sizes.
3. `terraform plan` then `terraform apply`.
4. **Save** sensitive outputs in a **password manager**, not in chat: `rds_address`, `rds_master_password` (sensitive), `cluster_name`, `configure_kubeconfig` hint.

### 4.4 Point kubectl at the cluster

```bash
aws eks update-kubeconfig --region <your-region> --name <cluster_name>
kubectl get nodes
```

### 4.5 Install AWS Load Balancer Controller (required for ALB Ingress)

The Helm chart’s Ingress uses `ingressClassName: alb`. Install the [AWS Load Balancer Controller](https://kubernetes-sigs.github.io/aws-load-balancer-controller/) in the cluster (IRSA, service account, Helm chart) per the official guide for your region and EKS version. **Verify** before the app: `kubectl get ingressclass` should show **`alb`**.

**If the Ingress has no `ADDRESS`:** LBC is the usual first place to check (see troubleshooting table in the EKS doc).

---

## Part 5 — App on EKS without Argo (Helm from laptop)

1. **Docker Hub** — this repo’s defaults use user **`devopsbatch23012025`**. You need a Hub [access token](https://docs.docker.com/security/for-developers/access-tokens/); for your fork, change `DOCKERHUB_USER` / `values.yaml` image repository names.

2. **Build and push** and **Helm** in one go (from repo root), after Terraform has run:

   **Bash / WSL / Git Bash**

   ```bash
   export DOCKERHUB_TOKEN='your-docker-hub-access-token'   # optional if you already docker login
   ./scripts/eks-helm-deploy.sh
   ```

   **PowerShell**

   ```powershell
   $env:DOCKERHUB_TOKEN = "your-docker-hub-access-token"
   .\scripts\eks-helm-deploy.ps1
   ```

   The script: builds with context `backend` / `frontend`, tags `latest`, pushes to Hub, and runs `helm upgrade --install` with RDS **host** and **password** from Terraform output.

3. **CORS and browser origin** — set `backend.corsOrigins` in `helm/election-survey/values.yaml` to your **ALB** URL. After the Ingress is ready, get the hostname:

   ```bash
   kubectl -n election-survey get ingress
   ```

4. Re-run `helm upgrade` with an extra `--set` or a values file override when you have the public URL, then resync pods if needed (see [HELM-DETAILS-AND-FLOWS.md](../HELM-DETAILS-AND-FLOWS.md)).

---

## Part 6 — GitHub, CI, and the GitOps “happy path”

**Goal:** push to **`main`**, CI runs security, **builds and scans** images, **publishes to Docker Hub**, and **commits** `helm/election-survey/values-cd-image.yaml`. The cluster, via **Argo CD**, only deploys what’s in **Git** (and pulls those **tags** from Hub). Details: [CICD-DEVSECOPS-GITOPS-CONFIGURATION.md](CICD-DEVSECOPS-GITOPS-CONFIGURATION.md).

### 6.1 On GitHub (browser + Settings)

1. Create a **repository** and push this code (or push your fork to `main`).
2. **Settings → Secrets and variables → Actions**:
   - **`DOCKERHUB_TOKEN`** — **required** for `release-secure` on `main` (read/write to Hub).
   - **`GH_PUSH_TOKEN`** (optional) — use if `GITHUB_TOKEN` is blocked from **pushing** to `main` (branch rules); fine-grained PAT: **Contents: Read and write** for that repo.
3. **Settings → Actions → General** — allow **Read and write** for the workflow to commit `values-cd-image.yaml` (or rely on a PAT in checkout).
4. [Optional] **Branch protection** for `main`: require the CI jobs you care about to pass (see the CICD doc).

### 6.2 On your laptop (Git + trigger CI)

1. `git add` / `commit` / `push` a change on a branch, open a **PR** to `main` (CI runs on the PR).
2. After review, **merge** to `main`. A push to `main` runs **`release-secure`**: security → push images → update `values-cd-image.yaml`.
3. A push that **only** changes `values-cd-image.yaml` is **ignored** by the CI `paths-ignore` so the bot’s commit does not re-run a full build loop.

4. In GitHub: **Actions** tab → confirm **`CI (DevSecOps)`** is green. On the repo, `git pull` and inspect `helm/election-survey/values-cd-image.yaml` for the new **7-character** image tags (short SHA of the commit that was built).

### 6.3 Edit the Argo `Application` once (laptop, kubectl)

1. In [`gitops/argocd/election-survey-app.yaml`](../gitops/argocd/election-survey-app.yaml), replace `repoURL: https://github.com/CHANGE_ME/election-survey.git` with **your** HTTPS URL (private repo needs a credential in Argo).

2. [Install Argo CD in the cluster](../ARGO-CD-SETUP-AND-ACCESS.md): `./scripts/install-argocd.sh` or `.\scripts\install-argocd.ps1` with `kubectl` pointed at EKS.

3. **Namespace + DB secret** (Argo uses `values-argo-cd.yaml` and **does not** create the password from the chart; you create a Secret named **`election-survey-secrets`** with `DB_NAME`, `DB_USER`, `DB_PASSWORD` matching **RDS** — see **ARGO** and **EKS** docs). Example keys match what the chart expects: see [`helm/election-survey/values-argo-cd.yaml`](../helm/election-survey/values-argo-cd.yaml).

4. **Apply** the Application:

   ```bash
   kubectl apply -f gitops/argocd/election-survey-app.yaml
   ```

5. Argo will **sync** the Helm path with `values.yaml`, `values-argo-cd.yaml`, and `values-cd-image.yaml` (the tags CI just wrote to Git). Nodes **pull** images from Docker Hub.

6. **Open Argo UI** (laptop: port-forward): see [ARGO-CD-SETUP-AND-ACCESS.md §5](../ARGO-CD-SETUP-AND-ACCESS.md).

### 6.4 Still required outside CI

- **`backend.dbHost`**, **CORS**, and often **Ingress host/ACM** in `values.yaml` are **environment-specific**. They are not set by GitHub Actions. Edit in Git, commit, and let Argo sync, or set via Argo’s parameter overrides if you add them to the project later.

---

## Part 7 — DAST (optional, after a public URL exists)

- [`../.github/workflows/dast-owasp-zap.yml`](../.github/workflows/dast-owasp-zap.yml) — run **manually** from the Actions tab, pass **`target_url`** = your ALB or CNAME. **DAST** does not replace SAST/SCA in CI.

---

## Part 8 — End-to-end timeline (one possible order)

1. **Laptop:** Node, Docker, git → clone.
2. **Laptop:** Postgres in Docker, `.env`, `backend` + `frontend` as in Part 2; confirm a survey **INSERT** works.
3. **Laptop + AWS:** Terraform (Part 4), kubeconfig, LBC, **`eks-helm-deploy`**, ALB address, CORS, manual test in browser. **or** push to `main` with secrets and use **Argo** + CI-built images.
4. **GitHub:** `DOCKERHUB_TOKEN`, protect `main` if you want; merge to `main` to exercise CI.
5. **EKS + Argo:** `election-survey-secrets`, `kubectl apply` Application, watch Argo UI until **Synced/Healthy**, open site via ALB.

---

## Part 9 — Tear down (save money)

1. **EKS + RDS + VPC** — in `terraform/`, `terraform destroy` (or destroy from your workspace). See **EKS** doc for order (ALB, leftover ELBs, etc.) if you created resources by hand.
2. **S3** bucket used for state — do not delete until you are sure you no longer need the state file; for bootstrap, follow the pattern in the EKS doc.
3. **GitHub** — no charges for this repo; revoking the Docker Hub token in Hub settings is good hygiene if you no longer use it.

---

## Part 10 — Where to read more (map)

| Topic | Document |
|--------|----------|
| App behaviour, local Vite+API | [`ARCHITECTURE.md`](../ARCHITECTURE.md) |
| Terraform, LBC, Helm, ALB, RDS | [`EKS-AND-TERRAFORM-ARCHITECTURE.md`](../EKS-AND-TERRAFORM-ARCHITECTURE.md) |
| Chart keys and `values` files | [`HELM-DETAILS-AND-FLOWS.md`](../HELM-DETAILS-AND-FLOWS.md) |
| Argo install, UI, password, Application | [`ARGO-CD-SETUP-AND-ACCESS.md`](../ARGO-CD-SETUP-AND-ACCESS.md) |
| GitHub Actions, secrets, branch policy | [`CICD-DEVSECOPS-GITOPS-CONFIGURATION.md`](CICD-DEVSECOPS-GITOPS-CONFIGURATION.md) |
| Repo overview | [`../README.md`](../README.md) |

If something in this runbook drifts from a script, **the script in the repository wins** — open an issue or PR to align the doc.
