# Helm — full reference, commands, how it runs, and interview questions

This document is the **single place** for **Helm** in this repo: what the chart contains, every important **value**, **commands** to install/upgrade/inspect, what happens **under the hood**, how that ties to **Kind traffic** (URL → Nginx → API → DB), and **interview-style** Q&A. For raw Kubernetes/Kind without Helm, see **`KIND-CLUSTER-AND-TRAFFIC.md`**. For the app’s business flow, see **`ARCHITECTURE.md`**.

---

## 1. What Helm is (in this project)

**Helm** packages Kubernetes YAML into a **Chart**: a directory with `Chart.yaml`, `values.yaml`, and `templates/*.yaml` that use the **Go template** language (`{{ .Values... }}`, `include`, `required`, etc.).

- **Helm 3** (current): the Helm **client** talks to the **Kubernetes API** only. There is **no Tiller** (unlike Helm 2). Release metadata (what you installed) is stored in the cluster (typically as a **Secret** in the `helm` release namespace, or the release namespace, depending on storage backend).

- **Release**: one installation of a chart, e.g. release name `election-survey` in namespace `election-survey`.

- **values**: inputs that override `values.yaml` (`--set`, `-f more-values.yaml`).

The chart path in this repository: **`helm/election-survey/`**.

---

## 2. Chart layout (every file)

| Path | Role |
|------|------|
| `helm/election-survey/Chart.yaml` | Chart **metadata** (name `election-survey`, version `0.1.0`, `apiVersion: v2`). |
| `helm/election-survey/values.yaml` | **Default configuration**; safe to commit except do not store real **passwords** in a committed override file. |
| `helm/election-survey/.helmignore` | Files **excluded** when `helm package` builds a `.tgz` (e.g. `.git`). |
| `helm/election-survey/templates/_helpers.tpl` | Reusable **template functions**: `election-survey.name`, `fullname`, `namespace`, `labels`, `secretName`, `corsOrigins`. |
| `helm/election-survey/templates/secret.yaml` | Renders a **Secret** with `stringData` keys `DB_NAME`, `DB_USER`, `DB_PASSWORD` **if** `auth.createSecret` and no `auth.existingSecret`. |
| `helm/election-survey/templates/configmap.yaml` | **ConfigMap** `postgres-init` with init SQL from `values.postgresql.initScript`. |
| `helm/election-survey/templates/persistence.yaml` | **PV** + **PVC** for Postgres when `persistence.enabled` (Kind **hostPath** + `nodeAffinity` to `persistence.pvNodeName`). |
| `helm/election-survey/templates/postgres-service.yaml` | **Headless Service** `postgres` (`ClusterIP: None`) for the StatefulSet. |
| `helm/election-survey/templates/postgres-statefulset.yaml` | **StatefulSet** `postgres`, mounts PVC or `emptyDir` if persistence disabled, init ConfigMap, `nodeAffinity` to `postgresNodeName`. |
| `helm/election-survey/templates/backend.yaml` | **Service** `backend` (ClusterIP) + **Deployment** (Express), initContainer `wait-pg`, `CORS_ORIGIN` from `backend.corsOrigins`, **worker** `nodeAffinity` from `workerNodeNames`. |
| `helm/election-survey/templates/frontend.yaml` | **Service** `frontend` (NodePort) + **Deployment** (Nginx+React), **worker** `nodeAffinity`. |
| `helm/election-survey/templates/NOTES.txt` | **Post-install notes** (shown on `helm install` / `helm get notes`). |

There is no **Ingress** in this chart; the browser entry is **NodePort** + Kind **`extraPortMappings`** (see Kind doc) or `kubectl port-forward`.

---

## 3. `values.yaml` — every knob (summary)

| Key | Purpose |
|-----|--------|
| `nameOverride`, `fullnameOverride` | Helm naming helpers; rarely need changing. |
| `auth.createSecret` | `true` → chart creates Secret; `false` with `auth.existingSecret` → you supply the Secret. |
| `auth.existingSecret` | If set, chart **does not** render `templates/secret.yaml`; Secret must already exist with keys `DB_NAME`, `DB_USER`, `DB_PASSWORD`. |
| `auth.secretName` | Name of the created or referenced Secret (default `election-survey-secrets`). |
| `auth.database`, `auth.username` | Default DB name and user. |
| `auth.password` | **Required** at install if creating Secret (e.g. `--set auth.password=...`). **Do not** commit real passwords in git. |
| `persistence.*` | Kind-style **hostPath** PV: `enabled`, `pvName`, `pvcName`, `size`, `hostPath`, `storageClass`, `reclaimPolicy`, `pvNodeName` (first worker with disk). |
| `postgresql.*` | Image, `resources`, multiline `initScript` (SQL). |
| `workerNodeNames` | List of **hostnames** for `nodeAffinity` (stateless app pods). |
| `postgresNodeName` | **Single** worker where Postgres and the PV are pinned (RWO + hostPath). |
| `backend.*` | Image `repository`+`tag`, `pullPolicy`, `dbHost`, `dbPort`, `corsOrigins`, Service `port`, `resources`. |
| `frontend.*` | Image, Service `type` (NodePort), `port` 80, `nodePort` 30081, `resources`. |

**After changing** `frontend.service.nodePort`, also update **Kind** `k8s/kind-config.yaml` `extraPortMappings` and **`backend.corsOrigins`** so the browser and API agree.

---

## 4. Commands (copy-paste)

Prerequisites: **kubectl** context points at your **Kind** cluster, **Helm 3** installed, **Docker** for builds, **kind** for `kind load`.

### 4.1. Dry run — see rendered YAML (no install)

```bash
helm template release-name ./helm/election-survey -n election-survey \
  --set auth.password=dev-only-local-password
```

- **`helm template`**: renders templates locally, **no** change to the cluster. Use to review YAML or pipe to a file.

```bash
helm install release-name ./helm/election-survey -n election-survey --create-namespace --dry-run --debug \
  --set auth.password=dev-only-local-password
```

- **`--debug`**: prints generated manifests on failure; useful for troubleshooting.

### 4.2. Install or upgrade (recommended: scripts that also build and load images)

**PowerShell** (from repo root):

```powershell
.\scripts\helm-install.ps1 -Password "your-secure-db-password"
```

**Bash**:

```bash
./scripts/helm-install.sh "your-secure-db-password"
```

The scripts: **`docker build`** both images, **`kind load docker-image`**, then **`helm upgrade --install`**.

**Manual** Helm only (images must already exist on the nodes):

```bash
helm upgrade --install election-survey ./helm/election-survey -n election-survey --create-namespace \
  --set auth.password=your-secure-db-password
```

**Custom values file** (gitignore it if it contains secrets):

```bash
helm upgrade --install election-survey ./helm/election-survey -n election-survey --create-namespace \
  -f my-prod-values.yaml
```

`my-prod-values.yaml` should at minimum set `auth.password` (or set `auth.existingSecret` and create the Secret separately).

### 4.3. Use an existing Secret (no password in Helm)

1. Create the Secret (example):

```bash
kubectl -n election-survey create secret generic election-survey-secrets \
  --from-literal=DB_NAME=election_survey \
  --from-literal=DB_USER=survey \
  --from-literal=DB_PASSWORD=your-secure-db-password
```

2. Install with:

```bash
helm upgrade --install election-survey ./helm/election-survey -n election-survey --create-namespace \
  --set auth.createSecret=false --set auth.existingSecret=election-survey-secrets
```

(If the Secret is created in the same namespace and matches key names, the chart’s workloads will use it.)

### 4.4. Inspect a live release

```bash
helm list -n election-survey
helm status election-survey -n election-survey
helm get values election-survey -n election-survey
helm get manifest election-survey -n election-survey
helm get notes election-survey -n election-survey
helm history election-survey -n election-survey
```

- **`get manifest`**: exact YAML that was **applied** (as stored with the release revision).

### 4.5. Uninstall and rollback

```bash
# Remove the release (workloads, ConfigMaps, etc. in the release are removed per resource annotations;
#  cluster-scoped PV may remain — see below)
helm uninstall election-survey -n election-survey

# Roll back to previous revision (if you did not uninstall)
helm rollback election-survey 1 -n election-survey
```

**Persistence:** a **pre-provisioned hostPath PV** is **not always** deleted by `helm uninstall` (cluster-scoped object; Helm 3 **tracks** it if the chart created it, but policy varies). You may need to `kubectl delete pv election-survey-pg` and clean **`.kind-data/postgres/`** on the laptop if you want a clean slate. See **`KIND-CLUSTER-AND-TRAFFIC.md`** for where data lives.

### 4.6. Package chart for distribution

```bash
cd helm
helm package election-survey
# Produces election-survey-0.1.0.tgz
```

---

## 5. How Helm runs under the hood (Helm 3)

```mermaid
flowchart TB
  subgraph cli["Helm client on your machine"]
    A[Read Chart.yaml + values + templates]
    B[Run Go text/template with values + Release object]
    C[YAML manifests in memory]
  end
  subgraph k8s["Kubernetes API server"]
    D[Apply or patch resources]
    E[Store release Secret / metadata in cluster]
  end
  A --> B --> C
  C -->|kubectl / same client library| D
  D --> E
```

1. **Merge values**: `values.yaml` < `-f` files < `--set` (later wins).
2. **Render** each file in `templates/` to YAML strings. Functions like `include` and `required` run here; failures stop the install.
3. **Helm 3** sends manifests to the API (create/update). **Adoption** and **Resource relationships** are tracked: release name, version, and chart metadata are stored (Helm 3 default storage: **Secret**-based in the **release namespace**).
4. **Hooks** (pre-install, post-install, etc.) are **not** used in this chart; install is a single apply batch with ordering per Kind resource rules.
5. **Idempotency**: `helm upgrade --install` = **if release missing → install**, else **upgrade** same release name.

**Tiller (Helm 2)**: not used. Nothing in the cluster “runs Helm” for normal installs; only the **client** and **kube-apiserver** participate.

---

## 6. End-to-end flow (this repo) — with Helm in the picture

1. **You** run the **Helm** command (or **`scripts/helm-install.*`**), after **Kind** cluster exists and **images** are loaded.
2. **Helm** renders: **Namespace** is not created by this chart; you use `-n election-survey --create-namespace` so `kubectl` creates the namespace, or you create it yourself.
3. **Rendered objects** (typical order is not strict; the API orders by kind):
   - **Secret** (if enabled) with DB creds
   - **ConfigMap** `postgres-init`
   - **PV** + **PVC** (if `persistence.enabled`)
   - **Service** `postgres` (headless) → **StatefulSet** `postgres-0` schedules on **`postgresNodeName`**
   - **Service** `backend` + **Deployment** (waits for Postgres) → **Pod** on a **worker** from `workerNodeNames`
   - **Service** `frontend` (NodePort) + **Deployment** → **Pod** on a worker
4. **Runtime path** in the running cluster is **the same** as the non-Helm manifests: **browser** → `localhost:30081` (NodePort + Kind mapping) → **Nginx** → `proxy_pass` to **`http://backend:5000`** → **Express** → **Postgres** at **`postgres:5432`**. For full step-by-step, read **`KIND-CLUSTER-AND-TRAFFIC.md`** section 4.

**Diff vs raw `k8s/*.yaml`:** same architecture; Helm only **templatizes** names, node lists, CORS, secrets, and optional persistence.

```mermaid
flowchart LR
  Helm[helm upgrade --install] --> R[Rendered YAML]
  R --> K[Kubernetes API]
  K --> S[Secret + CM + PV/PVC + Services + SatefulSet + Deployments]
  S --> U[User opens localhost:30081]
```

---

## 7. `scripts/helm-install.ps1` / `helm-install.sh` — what they do

| Step | Action |
|------|--------|
| 1 | Build `election-survey-backend:local` and `election-survey-frontend:local` (Docker). |
| 2 | `kind load docker-image ...` into cluster `$Cluster` (default `election-survey`) so `imagePullPolicy: Never` works. |
| 3 | `helm upgrade --install <release> ./helm/election-survey -n election-survey --create-namespace --set auth.password=...` |

**Password** source: **`-Password`** (PowerShell), first arg (bash), or env **`HELM_DB_PASSWORD`**.

**Flat YAML deploy** (without Helm) still available via `scripts/kind-deploy.ps1` in parallel; not duplicated here—use one path per environment to avoid two controllers fighting over the same PV name.

---

## 8. Troubleshooting (Helm-specific)

| Symptom | What to check |
|--------|----------------|
| `Error: required "Set auth.password..."` | Pass `--set auth.password=...` or use `auth.existingSecret` and disable `createSecret`. |
| `cannot re-use a name that is still in use` | Another release with same name; `helm list -A` and uninstall the old one or use a new release name. |
| `helm upgrade` changes nothing | Compare `helm get values` with your `-f` file; check `helm diff` (plugin) if installed. |
| **PV already exists** | A previous install left the PV; delete the release and **manually** `kubectl delete pv` if the chart cannot adopt it, then reinstall. |
| **Wrong CORS in browser** | `backend.corsOrigins` must include the exact origin (scheme+host+port) the browser uses. |

---

## 9. Interview questions — Helm, charts, and GitOps (with answer outlines)

### Core Helm

1. **What is the difference between Helm 2 and Helm 3?**  
   *Outline:* Helm 2 used **Tiller** with wide RBAC in the cluster; Helm 3 is **Tillerless**; releases stored as **Secrets** (or ConfigMaps) in the namespace; same client UX for install/upgrade, better security.

2. **What happens when you run `helm install`?**  
   *Outline:* merge **values** → **render** templates to YAML → **validate** → **apply** to API → **record** release revision. No long-running server in the cluster in Helm 3.

3. **How do you avoid committing secrets in `values.yaml`?**  
   *Outline:* **External Secrets** operator, **Sealed Secrets**, **SOPS**-encrypted values, **`--set` at CI** from a vault, **`existingSecret`**, or **Helm-secrets** plugin. Never commit raw production passwords.

4. **`helm upgrade` vs `helm install` vs `helm upgrade --install`.**  
   *Outline:* **install** = first revision only; **upgrade** = next revision; **upgrade --install** = *idempotent* one command for CD pipelines (common pattern).

5. **What is a chart **hook**? When would you use it?**  
   *Outline:* `Job` with annotation `helm.sh/hook: pre-install` / `post-upgrade`; runs once at that lifecycle; use for **DB migration**, **backups** before upgrade, **smoke test** after install. *This repo does not use hooks.*

6. **Subcharts and dependencies?**  
   *Outline:* `Chart.yaml` `dependencies` to bundle upstream charts (e.g. Bitnami PostgreSQL *instead of* our embedded stateful set); this project is a **single** top-level chart.

### This chart in particular

7. **Why is `imagePullPolicy: Never` for the app images?**  
   *Outline:* images are **loaded** into the Kind node with `kind load docker-image`, not pulled from a registry. In production, switch to a **registry** and `IfNotPresent` / `Always`.

8. **Why is Postgres in the same chart as the API instead of a subchart?**  
   *Outline:* simplicity for **learning**; production often uses a **managed DB** or a **dedicated** Postgres operator chart. Trade-off: coupling upgrade of app and DB.

9. **What break if you `helm install` twice with the same `pvName`?**  
   *Outline:* **Pre-existing PV** is cluster-scoped; second release may **fail to bind** PVC or **conflict**; design **one** release per environment or unique `persistence.pvName` per install.

### GitOps and delivery

10. **How would you deploy this with Argo CD or Flux?**  
    *Outline:* point application at **this chart** in Git (or packaged `.tgz`), supply values from **Secret**-managed sources or Kustomize overlays; use **separate** values for dev/stage/prod; avoid plain passwords in the repo.

11. **What is the difference between `helm template` and `helm install`?**  
    *Outline:* `template` **only** renders; **no** connection required for a dry spec check; `install` **applies** to the cluster and records a release.

---

## 10. Where to go next

| Document | Content |
|----------|--------|
| **`KIND-CLUSTER-AND-TRAFFIC.md`** | Kind nodes, NodePort, Nginx → API → Postgres, traffic diagrams, more interview Q on Kubernetes. |
| **`k8s/README.md`** | Creating the cluster and **non-Helm** `kubectl` apply (flat YAML) if you prefer. |
| **`ARCHITECTURE.md`** | App steps, data model, local Vite. |
| **`ARGO-CD-SETUP-AND-ACCESS.md`** | Install Argo CD, **UI / admin password**, Application for **GitOps**, `values-argo-cd.yaml`. |
| **`helm/election-survey/values.yaml`** | Source of defaults you override. |

*Keep this file updated when you add new values, hooks, or dependencies to the chart.*
