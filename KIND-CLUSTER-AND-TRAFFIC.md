# Kind cluster, components, and traffic flow (end-to-end)

This document explains **every major piece** of the local Kind setup: cluster shape, Kubernetes objects, how **http://localhost:30081** reaches the browser, and how a request moves through **Nginx (frontend) → Express (backend) → PostgreSQL (database)**.

For install and commands, see **`README.md`**. For app behaviour (forms, API), see **`../ARCHITECTURE.md`**.

---

## 1. What Kind is (in this project)

[Kind](https://kind.sigs.k8s.io/) runs a **real Kubernetes API** and **real nodes** as **Docker containers** on your machine. Your laptop is the “host”; each Kind “node” is a container. Nothing here runs in a public cloud—this is local development / learning only.

- **Cluster name:** `election-survey` (from `kind-config.yaml`).
- **Nodes (3):**
  | Node name (Kubernetes) | Kind role | Purpose in this project |
  |------------------------|-----------|-------------------------|
  | `election-survey-control-plane` | `control-plane` | Runs the Kubernetes control plane (API server, scheduler, etc.). **No app database mount.** Optional **host port 30081** is mapped into this node so the browser can reach the **NodePort** on Docker Desktop. |
  | `election-survey-worker` | `worker` | **First worker.** Hosts the **hostPath** for Postgres (`.kind-data/postgres` on the laptop → `/data/election-survey-pg` in the node). The **Postgres StatefulSet** is forced here by `nodeAffinity`. |
  | `election-survey-worker2` | `worker` | **Second worker.** Used for **stateless** app pods (backend/frontend) so they are **not** on the control plane. No Postgres disk mount. |

- **Namespace:** all application objects live in **`election-survey`**.

---

## 2. Files in `k8s/` and what each one does

| File | What it defines |
|------|-----------------|
| `kind-config.yaml` | Kind **cluster** shape: 1 control plane + 2 workers, `extraPortMappings` (host **30081**), `extraMounts` (laptop **`.kind-data/postgres` → first worker’s `/data/election-survey-pg`)**. |
| `00-namespace.yaml` | Namespace `election-survey`. |
| `10-postgres-pv-pvc.yaml` | **PersistentVolume** (hostPath on the **first worker** at `/data/election-survey-pg`, `nodeAffinity` = `election-survey-worker`) + **PersistentVolumeClaim** `postgres-data` (manual storage class, pre-bound to that PV). |
| `11-configmap-init.sql.yaml` | **ConfigMap** `postgres-init` with `01-init.sql` (table definition); mounted into Postgres for first-time init. |
| `12-secrets.env.example` | **Template** for `secrets.env` (not applied). Values become Secret `election-survey-secrets` (DB name, user, password). You copy to `k8s/secrets.env` (gitignored) and the deploy script creates the Secret. |
| `20-postgres.yaml` | **Service** `postgres` (headless, `ClusterIP: None`) + **StatefulSet** `postgres` (1 replica, PVC, init SQL mount, `nodeAffinity` to `election-survey-worker`). |
| `30-backend.yaml` | **Service** `backend` (ClusterIP **5000**) + **Deployment** (Express API image `election-survey-backend:local`, `nodeAffinity` to both workers, initContainer waits for Postgres). |
| `40-frontend.yaml` | **Service** `frontend` (NodePort **30081** → target port 80) + **Deployment** (Nginx+React `election-survey-frontend:local`, `nodeAffinity` to both workers). |
| `README.md` | How to create the cluster, secrets, and run **`scripts/kind-deploy.ps1`** / **`kind-deploy.sh`**. |
| `KIND-CLUSTER-AND-TRAFFIC.md` | This document. |

Container images are built from **`../backend/Dockerfile`** and **`../frontend/Dockerfile`**, then **`kind load docker-image`** so nodes use `imagePullPolicy: Never` for the app.

---

## 3. Every Kubernetes object (quick inventory)

- **Namespace:** `election-survey`
- **Storage:** PV `election-survey-pg`, PVC `postgres-data` (in namespace)
- **Config:** ConfigMap `postgres-init`
- **Secret:** `election-survey-secrets` (from `secrets.env` via script)
- **Workloads:** StatefulSet `postgres`; Deployments `backend`, `frontend`
- **Services:**
  - `frontend` – **NodePort 30081** (HTTP to Nginx)
  - `backend` – **ClusterIP** port 5000 (API only **inside** the cluster)
  - `postgres` – **headless** ClusterIP **None** (port 5432) for the Postgres **StatefulSet**

**Scheduling:** `nodeAffinity` on the pods ensures **app workloads** land on `election-survey-worker` or `election-survey-worker2` only, **not** the control plane. **Postgres** is restricted to `election-survey-worker` so it co-locates with the **hostPath** volume.

---

## 4. Traffic flow: you type a URL in the browser

This section is the “**URL → frontend → backend → database**” path in detail.

### 4.1. Opening the web UI (`GET /`, static assets)

```mermaid
flowchart LR
  B[Browser on laptop]
  CP[Kind control-plane node]
  NP[NodePort Service frontend]
  Pfe[Nginx Pod on a worker]
  B -->|"http://localhost:30081"| CP
  CP -->|extraPortMappings + kube-proxy| NP
  NP --> Pfe
```

**Steps in plain language:**

1. The browser requests **`http://localhost:30081/`** (or the same for JS/CSS under `/assets/…`).
2. On **Docker Desktop (Windows/macOS)**, a plain **NodePort** is often **not** listening on the host, so `kind-config.yaml` adds **`extraPortMappings`**: **host `0.0.0.0:30081`** is forwarded to **port 30081 on the `election-survey-control-plane` container** (the Kind “node”).
3. **Inside the cluster**, the **NodePort `Service` `frontend`** in namespace `election-survey` declares **port 80 in the Service**, **30081** on the nodes, and selects pods with `app: frontend`. **kube-proxy** (on whichever node received the connection) sends traffic to a **ready** Nginx **Pod** (usually on a **worker**).
4. The **Nginx** container serves static files from the Vite build (`try_files` → `index.html` for the SPA).

So: **URL (localhost:30081) → host port mapping (Kind) → Service `frontend` (NodePort) → Nginx Pod.** No backend is involved for static pages.

**If 30081 still fails:** use **`kubectl port-forward -n election-survey svc/frontend 30081:80`** (see **`README.md`**) to attach **localhost:30081** on the host directly to **Service/frontend:80**—this bypasses NodePort/Docker edge quirks.

---

### 4.2. Submitting the form (`POST /api/surveys`)

The React app (in the browser) issues **`POST /api/surveys`** to the **same origin** as the page—so the browser sends it to **the same host and port** the UI uses (**localhost:30081**), on path **`/api/...`**.

**Inside the Nginx container** (`../frontend/nginx.conf`):

- `location /api { proxy_pass http://backend:5000; ... }`  
- **Upstream host `backend`** is **not** a Linux hostname in the image—it is a **DNS name** inside the cluster.

**kubernetes DNS (same namespace `election-survey`):**

- `backend` → the **Service** `backend` (ClusterIP), port **5000** → one of the **backend Pods** (port 5000, Express).
- The Express process validates the JSON and issues SQL to **Postgres**.

**So for API calls:**

1. **Browser** → `POST https?://localhost:30081/api/surveys` (same as UI origin).
2. **Nginx (frontend Pod)** → reverse proxy to **`http://backend:5000`** (HTTP to the `backend` **Service**).
3. **kube-proxy** routes **Service `backend:5000`** to a **ready backend Pod** (on worker1 or worker2).
4. **Express** reads `DB_HOST`, `DB_NAME`, `DB_USER`, `DB_PASSWORD` (from the Secret), connects to **`postgres:5432`**.

**Postgres name resolution:**

- `postgres` resolves to the **Service** `postgres`. The Service is **headless** (`ClusterIP: None`); the endpoints are the StatefulSet pod(s), typically **`postgres-0`**. The DB listens on the **Pod**’s port **5432**.

**Data path on disk (Postgres only):**

- The **Pod `postgres-0`** mounts the **PVC** `postgres-data` at `/var/lib/postgresql/data`.
- That **PVC** is bound to a **hostPath** PV on **`election-survey-worker`** at **`/data/election-survey-pg`**, which (via Kind) is the same bits as **`<repo>/.kind-data/postgres/`** on your **laptop**.

**Sequence (overview):**

```mermaid
sequenceDiagram
  participant U as Browser
  participant N as Nginx in frontend Pod
  participant Sb as Service backend
  participant API as Express in backend Pod
  participant Sp as Service postgres
  participant PG as Postgres pod postgres-0
  participant D as PV on worker disk

  U->>N: POST /api/surveys
  N->>Sb: proxy to backend:5000
  Sb->>API: TCP to Pod
  API->>Sp: connect postgres:5432
  Sp->>PG: route to postgres-0
  PG->>D: read/write RWO volume
  PG-->>API: row inserted
  API-->>N: 201 JSON
  N-->>U: 201 JSON
```

**Why Nginx in front of the API?**

- The browser only talks to **one origin** (no CORS for simple same-origin `POST` to `/api/...` from the same host/port).
- You do **not** need to set `VITE_API_BASE` for the built image when the UI and `/api` share the same Nginx `server`.

**CORS:** the backend’s `CORS_ORIGIN` env (in `30-backend.yaml`) lists **`http://localhost:30081`** and **`127.0.0.1:30081`** (and Vite in dev) so that if the browser ever used a different origin, preflight would still be allowed. Same-origin as above usually avoids CORS for the `POST` itself.

---

## 5. Ports and protocols (summary)

| Where | Port / path | Role |
|--------|-------------|------|
| Laptop browser | `http://localhost:30081` | **Only** user-facing entry for the Kind-based UI. |
| Kind control-plane container (from host) | 30081 | `extraPortMappings` → makes NodePort reachable on Docker Desktop. |
| **Service** `frontend` (NodePort) | 80 (cluster), **30081** (NodePort) | Target: Nginx **:80** in the frontend **Pod**. |
| **Service** `backend` (ClusterIP) | 5000 | `backend.election-survey.svc.cluster.local:5000` in-cluster. |
| **Service** `postgres` (headless) | 5432 | Points at **StatefulSet** `postgres-0:5432`. |
| **Postgres Pod** | 5432 | `POSTGRES_*` from Secret, data on PVC. |

**Nothing in this stack exposes the database port 5432 to the public internet** unless you add another Service (not included).

---

## 6. How deploy scripts fit in

`scripts/kind-deploy.ps1` and `scripts/kind-deploy.sh` typically:

1. `docker build` the backend and frontend images with tag `*:local`.
2. `kind load docker-image ...` for cluster **`election-survey`** so every node can run those images.
3. `kubectl apply` the YAML files in a sensible order.
4. Create/update **Secret** from `k8s/secrets.env` (not committed).

The API **creates or migrates** the `survey_responses` table on startup in addition to optional **init** SQL in the first Postgres data dir (see `../db/init.sql` and the ConfigMap).

---

## 7. Mental model: “three tiers” in this repo

| Tier | In Kubernetes | Traffic |
|------|---------------|--------|
| **Presentation** | **Deployment** `frontend` (Nginx + static React) | In from **NodePort 30081**; out to `backend:5000` for `/api`. |
| **Application** | **Deployment** `backend` (Express) | In from **Service `backend`**; out to `postgres:5432`. |
| **Data** | **StatefulSet** `postgres` + **PVC** + **PV** (hostPath on first worker) | In from **Service `postgres`**; persistent files on **`.kind-data/postgres`**. |

This matches the “microservice style” split: separate Deployments/StatefulSet, **HTTP** between UI and API, **Postgres wire protocol** between API and DB, all **inside the cluster** except the single browser entry point (NodePort or port-forward).

---

## 8. Glossary (short)

| Term | Here |
|------|------|
| **Node** | A Kind “machine” (one Docker container) running kubelet. |
| **NodePort** | A Service type that opens a high port (here **30081**) on every node; combined with `extraPortMappings` on the control plane so the **host** can use **localhost:30081**. |
| **ClusterIP** | A virtual in-cluster IP for a Service; **backend** and the logical part of **postgres** use this for discovery. |
| **Headless Service** | `clusterIP: None`—**DNS** for **StatefulSet** members (e.g. `postgres-0.postgres...`). We still use the short name **`postgres:5432`** for clients in the same namespace. |
| **kube-proxy** | Forwards **Service** IPs/ports to **Pod** IPs. |
| **RWO** | **ReadWriteOnce** volume: one node at a time; why Postgres and its PVC are pinned to **one worker** and `replicas: 1`. |
| **StatefulSet** | Stable pod name, ordered scale; used for **Postgres**; **not** for Nginx+React or the API. |

---

## 9. If you change something

- **Change NodePort** (e.g. away from 30081): update **`40-frontend.yaml`**, `CORS_ORIGIN` in **`30-backend.yaml`**, **`k8s/kind-config.yaml` `extraPortMappings`**, and this doc.
- **Rename cluster** in `kind-config.yaml`: node **hostnames** like `election-survey-worker` change; update **PV** `nodeAffinity` and any docs that name nodes.

---

*This file is the single place for **Kind + traffic** depth; `README.md` stays a short how-to, and `../ARCHITECTURE.md` stays the product / application flow.*
