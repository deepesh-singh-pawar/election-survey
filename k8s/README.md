# Run on Kind (local Kubernetes) with data on your laptop

**Deep dive (cluster layout, every manifest, URL → Nginx → API → Postgres, interview Q&A):** **`../KIND-CLUSTER-AND-TRAFFIC.md`**. **Helm** (chart, all values, commands, under-the-hood, interview Q): **`../HELM-DETAILS-AND-FLOWS.md`**. **Argo CD** (install, access, password, Application): **`../ARGO-CD-SETUP-AND-ACCESS.md`**.

The cluster has **one control plane** and **two worker** nodes. Application pods are scheduled **only on workers** (`nodeAffinity`), not on the control plane. PostgreSQL’s host volume is on the **first worker** only (`election-survey-worker`); the host path **`.kind-data/postgres/`** (under this repo) is `extraMount`’d to `/data/election-survey-pg` on that worker so data survives pod restarts and (with the same `kind-config`) can survive recreating the cluster.

## Prerequisites

- [Docker](https://docs.docker.com/get-docker/)
- [Kind](https://kind.sigs.k8s.io/docs/user/quick-start/#installation)
- `kubectl` matching your cluster version
- (Windows) WSL2 or equivalent if Kind documents require it

## 1. Create the cluster (one time or after you delete a cluster)

From the **repository root**:

```bash
kind create cluster --config k8s/kind-config.yaml
```

This names the cluster `election-survey` and brings up `election-survey-control-plane`, `election-survey-worker`, and `election-survey-worker2`. The first worker gets the `extraMount` of `.kind-data/postgres` → `/data/election-survey-pg` (so the PV in `10-postgres-pv-pvc.yaml` matches that node). If a relative `hostPath` in `kind-config.yaml` is problematic, use an **absolute** path to a folder you own.

## 2. Create secrets

```bash
cp k8s/12-secrets.env.example k8s/secrets.env
# Edit k8s/secrets.env; set a strong DB_PASSWORD
```

`secrets.env` is gitignored.

## 3. Build, load images, and apply

**PowerShell (from repo root):**

```powershell
./scripts/kind-deploy.ps1
```

**Bash:**

```bash
chmod +x scripts/kind-deploy.sh
./scripts/kind-deploy.sh
```

The script builds `election-survey-backend:local` and `election-survey-frontend:local`, runs `kind load docker-image` for the `election-survey` cluster, applies the manifests, and updates the `election-survey-secrets` object from `k8s/secrets.env`.

**Stateful vs stateless:** Postgres is a **StatefulSet** (stable pod name `postgres-0`, headless Service, ordered restarts; PVC from `10-postgres-pv-pvc.yaml`, **replicas: 1** for RWO). Backend and frontend stay **Deployments** (stateless).

## 4. Use the app

The UI is exposed on **NodePort 30081** and, on Docker Desktop, `k8s/kind-config.yaml` also maps **host 30081 → the cluster** so **http://localhost:30081** works from your browser. If the cluster was created **before** that `extraPortMappings` block was added, recreate the cluster (or use port-forward below).

- **http://localhost:30081** or **http://127.0.0.1:30081**

**If the page does not load (common on Windows / Docker Desktop):** NodePort is not always published to the host. Use a port-forward in a separate terminal and keep it running:

```bash
kubectl port-forward -n election-survey svc/frontend 30081:80
```

Then open **http://localhost:30081** again.

The API is available inside the cluster at `http://backend:5000` (Nginx in the frontend pod proxies `/api` there). To call the API from your machine:

```bash
kubectl port-forward -n election-survey svc/backend 5000:5000
```

## 5. Where the database files live

| Location | What |
|----------|------|
| **`<repo>/.kind-data/postgres/`** on your computer | DataKind bind-mount source (see `kind-config.yaml` `extraMounts`) |
| **`/data/election-survey-pg`** on the kind node | Same data as seen by Kubernetes; the PV is `hostPath` here |

The PVC `postgres-data` is bound to PV `election-survey-pg` and uses a manual storage class. Deleting the **namespace** or **Postgres pod** does not delete this directory unless you remove the PV/PVC and delete the host folder on purpose.

## 6. Tear down and keep data

- Delete the cluster: `kind delete cluster --name election-survey`  
- Keep **`.kind-data/postgres/`** to preserve data. Recreate the cluster with the same `kind-config` and re-run the deploy script.

## 7. Troubleshooting

- **Switched Postgres from Deployment to StatefulSet** (or apply errors on `20-postgres.yaml`): remove the old workload first, then re-apply: `kubectl delete deployment postgres -n election-survey --ignore-not-found` then `kubectl apply -f k8s/20-postgres.yaml` (or run the deploy script after deleting the old Deployment). Data in the PVC is kept.
- **Cannot open http://localhost:30081**: On **Docker Desktop (Windows/macOS)**, Kind’s NodePort is not always reachable until you either (1) add `extraPortMappings` for 30081 on the control plane in `k8s/kind-config.yaml` and **recreate** the cluster, or (2) run `kubectl port-forward -n election-survey svc/frontend 30081:80` and try again.
- **ImagePullBackOff / ErrImagePull**: The manifest uses `imagePullPolicy: Never` for app images. You must run the **deploy script** (or `kind load docker-image` manually) so images exist in the node.
- **Postgres `Pending` PVC**: The PV in `10-postgres-pv-pvc.yaml` must target the node that has the disk mount: **`election-survey-worker`**, not the control plane.
- **CORS in browser**: Backend allows `http://localhost:30081` and the Vite dev port. Adjust `CORS_ORIGIN` in `k8s/30-backend.yaml` if you use a different access pattern.
