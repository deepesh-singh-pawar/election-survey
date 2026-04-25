# CI/CD, DevSecOps, and GitOps — complete configuration guide

This document is the **single place** to configure **GitHub Actions** (CI + CD), **secrets**, **Argo CD** on **EKS**, and the **end-to-end flow**: **merge to `main` → images on Docker Hub → Git commit with new image tags → Argo CD sync → pods on EKS updated**.

---

## 1. What runs where (summary)

| Layer | Tool | Purpose |
|--------|------|--------|
| **CI** | `.github/workflows/ci-devsecops.yml` | **All security + tests first** (CodeQL, Semgrep, Gitleaks, Trivy IaC+FS+images, `npm test`, strict `npm audit`). On **`main`**, after every gate: **build** → **Trivy** on those images (block CRIT/HIGH) → **push the same images to Docker Hub** → **commit** `values-cd-image.yaml`. *Nothing is published until scans pass.* |
| **CI (DAST)** | `.github/workflows/dast-owasp-zap.yml` | **Manual** (`workflow_dispatch`): **OWASP ZAP** baseline against a **live URL** (after ALB is up) |
| **CD (to cluster)** | **Argo CD in EKS** (no second build workflow) | Argo **pulls** the repo. The cluster deploys only **tags that CI vetted and pushed** to Docker Hub. |
| **Dependencies** | `.github/dependabot.yml` | Weekly **npm** + **GitHub Actions** update PRs |
| **GitOps** | `gitops/argocd/election-survey-app.yaml` + Argo in cluster | **Reconcile** cluster with Git: desired state = `helm/election-survey` + `values*.yaml` |

**Flow in one sentence:** Merge to `main` → **CI** runs SAST/SCA/container checks → **if all pass**, CI pushes `devopsbatch23012025/election-survey-*:<short-sha>` and commits **`values-cd-image.yaml`** → **Argo CD** syncs Git → `kubelet` **pulls those tags** from Docker Hub → EKS **rolls** Deployments. There is **no** separate image build in “CD”.

**Reality check:** *“No security breach”* is a goal, not a guarantee. Tools cut risk; DAST, pen tests, and process still apply.

**First-time setup (laptop, AWS, Git, Argo in order):** [STEP-BY-STEP-STACK-RUNBOOK.md](STEP-BY-STEP-STACK-RUNBOOK.md)

---

## 2. GitHub repository settings (checklist)

### 2.1 Branch protection (recommended for `main`)

- **Settings → Branches → Branch protection rules → Add** for `main`
  - Require a pull request before merging
  - Require status checks: e.g. **`test-and-build`**, **`trivy-fs-iac`**, **`release-secure`** (on `main`), `codeql`, `semgrep`, `gitleaks`, `trivy-images` (on PRs / `develop`)
  - Do **not** block on **DAST** (manual)

### 2.2 Actions permissions

- **Settings → Actions → General**
  - **Actions permissions:** Allow all actions, or allow GitHub/verified creators
  - **Workflow permissions:** *Read and write* is required for the **CI `release-secure` job** to **push** the `values-cd-image.yaml` commit. Use: **Read repository contents and packages permissions** + allow **read and write** for **Actions** (repo token can then push, subject to branch rules).

The **`release-secure` job** sets at job level:

```yaml
permissions:
  contents: write
```

so the workflow can `git push` the GitOps commit to `main`.

If your organization **restricts** `GITHUB_TOKEN` from pushing to protected branches, you must use a **Personal Access Token (PAT)** or **GitHub App** with `contents: write` and add it as a **repository secret** (e.g. `GIT_TOKEN`), then in CD use:

```yaml
- uses: actions/checkout@v4
  with:
    token: ${{ secrets.GH_PUSH_TOKEN }}
```

and `git push` with that token. *Documented here so you can switch without rewriting the whole pipeline.*

### 2.3 Secrets to create (Settings → Secrets and variables → Actions)

| Secret | Required for | What to put |
|--------|----------------|-------------|
| **`DOCKERHUB_TOKEN`** | **CI** (`release-secure` on `main`) | Docker Hub [access token](https://docs.docker.com/security/for-developers/access-tokens/) (read/write) for user **`devopsbatch23012025`** (or the account that owns the repos) |
| **`DAST_STAGING_URL`** (optional) | future automation | Public URL of the app for scheduled ZAP — not used by the minimal DAST workflow; use `workflow_dispatch` and paste URL |
| **`GH_PUSH_TOKEN`** (optional) | `release-secure` if `GITHUB_TOKEN` cannot push to `main` | Fine-grained PAT: **Contents: Read and write**, only this repo. Checkout uses `GH_PUSH_TOKEN` if set, else `GITHUB_TOKEN`. |

**Not** stored in Git: `backend.dbHost` / RDS password — still created in the cluster (Kubernetes Secret) per **`EKS-AND-TERRAFORM-ARCHITECTURE.md`**.

### 2.4 Dependabot and Dependabot security updates

- Enable **Dependabot security updates** and **version updates** in **Settings → Code security and analysis** (if available on your plan).
- The `dependabot.yml` file in the repo already configures weekly **npm** and **Actions** PRs.

---

## 3. DevSecOps tools (what each one does in this repo)

| Category | Tool | In workflow | Notes |
|-----------|------|-------------|--------|
| **SAST (code)** | [CodeQL](https://codeql.github.com/) | `codeql` job | JavaScript analysis; results in **Security** tab (Code scanning) on supported plans |
| **SAST (patterns)** | [Semgrep](https://semgrep.dev/) | `semgrep` | Rule packs `p/ci`, `p/javascript`, `p/security-audit` |
| **Secrets in Git** | [Gitleaks](https://github.com/gitleaks/gitleaks) | `gitleaks` | Detects high-entropy strings and common secret patterns in history |
| **Dependencies (SCA)** | `npm audit` | `test-and-build` | **High** and above **fail the job** (strict) |
| **PR dependency gate** | [Dependency Review](https://github.com/actions/dependency-review-action) | `dependency-review` | Compares base vs head; **fails** on new high+ issues; `continue-on-error` only for **fork** PRs (no dependency graph API) |
| **IaC / misconfiguration** | [Trivy](https://aquasecurity.github.io/trivy/) | `trivy-fs-iac` | `config` scan on `terraform/` |
| **Filesystem (CVEs in supply chain** | Trivy | `trivy-fs-iac` | `fs` scan; `.trivyignore` ignores `node_modules`, `.terraform` |
| **Container (CVEs)** | Trivy | `trivy-images` (PR / `develop`) and **`release-secure` ( `main` )** | **PR:** scan after build, **no push**. **`main`:** build → Trivy must pass (CRITICAL/HIGH) **then** push the **same** images to Docker Hub |
| **DAST** | [OWASP ZAP](https://www.zaproxy.org/) (baseline) | `dast-owasp-zap` | **Dynamic** scan; needs a **running** app — use **after** EKS/ALB is up |

**OWASP in name:** ZAP is an OWASP project. **Dependency-Review** + **npm audit** + **Trivy** address **OWASP** “A06 Vulnerable and outdated components” style risks.

---

## 4. Git (`values-cd-image.yaml`) and in-cluster “CD”

- File: **`helm/election-survey/values-cd-image.yaml`**
- **Only** overrides **`backend.image.tag`** and **`frontend.image.tag`** with a **7-character prefix** of the **Git** commit that passed **CI** and for which **images were pushed** (same commit as the merge to `main`).
- The **Argo CD** Application (see `gitops/argocd/election-survey-app.yaml`) merges, in order:
  1. `values.yaml` — base (Docker Hub `repository`, RDS placeholders, CORS, ingress)
  2. `values-argo-cd.yaml` — no chart-generated DB secret; `existingSecret: election-survey-secrets`
  3. **`values-cd-image.yaml`** — **image tags** from the **CI** `release-secure` run

**Why a second commit?** Argo’s source of truth stays **Git**. **CI** writes the new tag into Git *after* security and image scans succeed; Argo diffs and applies. EKS then **pulls** those tags from Docker Hub. There is **no** separate workflow that re-builds images for deployment.

**No infinite loop:** On **push** events, the CI workflow uses **`paths-ignore: helm/election-survey/values-cd-image.yaml`**. A push that **only** changes that file (the GitHub Actions bot commit) **does not** re-run **build/test/security** — so the bot does not re-trigger a full pipeline for every GitOps update.

**Docker Hub user:** `devopsbatch23012025`. Repos: **`election-survey-backend`**, **`election-survey-frontend`**. The workflow also tags **`main`** on the image; Helm **pins** the **short SHA** tag in `values-cd-image.yaml`.

**Required secret (for `main` releases):** `DOCKERHUB_TOKEN`.

---

## 5. Argo CD on EKS (one-time and ongoing)

1. **Install Argo CD** in the EKS cluster (if not already):
   - `scripts/install-argocd.sh` or `scripts/install-argocd.ps1`
   - Or upstream manifest from Argo’s docs
2. **Create** the `election-survey` namespace and **DB** secret (`DB_*` matching **RDS**), as in **`ARGO-CD-SETUP-AND-ACCESS.md`**, **`EKS-AND-TERRAFORM-ARCHITECTURE.md`**, and `values-argo-cd.yaml`.
3. **Edit** `gitops/argocd/election-survey-app.yaml` → replace **`spec.source.repoURL`** with your real **HTTPS** Git URL (e.g. `https://github.com/<org>/election-survey.git`).
4. **Set** `targetRevision: main` (or the branch you use for production).
5. **Apply:**  
   `kubectl apply -f gitops/argocd/election-survey-app.yaml`
6. **Repository credentials:** If the repo is **private**, in Argo: `argocd repo add` with a PAT, or the UI **Settings → Repositories**.
7. **First sync:** Ensure **`values.yaml`** has the correct `backend.dbHost` and `backend.corsOrigins` for your ALB; these are **not** set by the CI job (infrastructure- and environment-specific).

**After that:** any new commit on `main` that changes images (from **CI** `release-secure`) or Helm templates will be **reconciled** by Argo within the **sync** interval (default ~3 minutes) or immediately if you use a webhook.

---

## 6. DAST: when and how to run

1. Deploy the stack so the **ALB** URL works over HTTP or HTTPS.
2. In GitHub: **Actions → DAST (OWASP ZAP Baseline) → Run workflow** → enter **`target_url`**, e.g. `https://k8s-xxx.elb.amazonaws.com` or your CNAME.
3. Check the **job log** for findings. Tuning: add a **ZAP** rules file (e.g. `.zap-rules.tsv`) in the repo and reference it in the action `with:` when you are ready (see [zaproxy/action-baseline](https://github.com/zaproxy/action-baseline)).

DAST is **not** a substitute for **SAST/SCA**; it finds **runtime** and **config** issues (headers, missing cookies, obvious XSS/flags) on a **live** stack.

---

## 7. Optional hardening (later)

- **More Trivy / audit strictness** — e.g. **MEDIUM** in Trivy, or SLSA/attestations, when the team is ready to tune false positives.
- **Snyk, SonarQube, Checkov** — add parallel jobs; store tokens as secrets.
- **Argo CD Image Updater** — alternative model: tags in registry without a Git commit; this repo **uses Git** as source of truth via `values-cd-image.yaml`.
- **Sealed Secrets / External Secrets** for RDS password instead of a raw Kubernetes Secret.
- **OIDC to AWS** from GitHub Actions to run tests against a dev cluster without long-lived AWS keys.

---

## 8. File map (pipelines and GitOps)

| Path | Role |
|------|------|
| `.github/workflows/ci-devsecops.yml` | **Security** → (on `main` only) **push to Docker Hub** + `values-cd-image.yaml` |
| `.github/workflows/dast-owasp-zap.yml` | ZAP DAST (manual) |
| `.github/dependabot.yml` | Dependency PRs |
| `helm/election-survey/values-cd-image.yaml` | **Image tags** written by **CI** after scans pass |
| `gitops/argocd/election-survey-app.yaml` | Argo `Application` CR (apply once per cluster) |
| `EKS-AND-TERRAFORM-ARCHITECTURE.md` | AWS VPC, EKS, RDS, LBC, Docker Hub |
| `ARGO-CD-SETUP-AND-ACCESS.md` | Argo UI, password, Git | 

---

## 9. Quick verification commands

```bash
# After merge to main, confirm CI `release-secure` ran and new commit on main updates values-cd-image.yaml
git pull
git show HEAD:helm/election-survey/values-cd-image.yaml

# In cluster
kubectl -n argocd get app election-survey
kubectl -n election-survey get deploy -o wide   # image tags
```

This completes the **configuration** story: wire **secrets**, **Argo**, **EKS/RDS/ALB** from the other docs, then rely on **Git** + **Argo** for **continuous** delivery to the cluster.
