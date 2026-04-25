# Election Survey — architecture and flows

This document explains how the app is structured, how traffic moves between parts, and what happens at each **user step** so you can onboard quickly. **Deployment** on this branch is **AWS (EKS + RDS + ALB)** with container images on **Docker Hub** (`devopsbatch23012025/...`); see **`EKS-AND-TERRAFORM-ARCHITECTURE.md`** and **`HELM-DETAILS-AND-FLOWS.md`**.

---

## 1. High-level system (three tiers)

The app is split into **three deployable concerns**: browser UI, HTTP API, and database. On EKS they run as **Pods**; the database is **Amazon RDS (PostgreSQL)**.

```mermaid
flowchart TB
  subgraph User
    B[Web browser]
  end

  subgraph AWS["AWS (EKS + ALB + RDS)"]
    subgraph FE["Frontend tier"]
      N[Nginx + static React app]
    end
    subgraph BE["Backend tier"]
      API[Node.js / Express API]
    end
    subgraph Data["Data tier"]
      PG[(RDS PostgreSQL)]
    end
  end

  B -->|"HTTP(s)"| N
  N -->|"/api/* proxied"| API
  API -->|"DB credentials from env"| PG
```

| Tier | Technology | Role |
|------|--------------|------|
| **Presentation** | React (Vite build) + Nginx | Screens, validation in the browser, calls `/api/...` |
| **Application** | Express (`backend/`) | REST API, validation on the server, SQL writes |
| **Data** | PostgreSQL (RDS) | Persists one row per completed survey |

**Typical entry (production-like):** public **ALB** DNS or your **CNAME** → **Ingress** → Nginx. For **local dev** without the cluster, you can run **Vite** on **5173** and the API on **5000** with `vite.config.js` proxying `/api` (see below).

**Ports to know:** **5000** (API), **80** (Nginx in Pod), **5432** (Postgres; private in VPC).

---

## 2. What each service does

- **Nginx (in cluster)** or **Vite (dev):** the browser often uses **one origin** for the SPA and `/api`, so a separate public API base URL is not always needed.
- **Express** implements `GET /api/health` and `POST /api/surveys`, uses `DB_*` for RDS, and creates/updates the `survey_responses` table on startup.
- **PostgreSQL (RDS)** stores `survey_responses`. A **reference** schema is in `db/init.sql` (the API also ensures the table exists).

---

## 3. End-to-end request flow (submit a survey)

```mermaid
sequenceDiagram
  participant U as Browser
  participant N as Nginx
  participant A as API Express
  participant P as PostgreSQL

  U->>N: POST /api/surveys JSON body
  N->>A: same request forwarded to backend:5000
  A->>A: Validate name, email, age, state, city, country, vote
  A->>P: INSERT INTO survey_responses …
  P-->>A: new row id + created_at
  A-->>N: 201 + JSON
  N-->>U: 201 + JSON
  U->>U: Show Thank you screen
```

---

## 4. User journey (wizard)

The UI is a **2-step** wizard plus a **thank-you** state. (Step text and fields are unchanged in code.)

| Step / state | What the system does |
|--------------|------------------------|
| **Step 1** | Collects name, age, email, state, city, country (all required in UI). |
| **Step 2** | Vote (BJP / Congress / Other); **Submit** sends `POST /api/surveys` with all fields. |
| **Thank you** | Shown after **201** from the API. |

---

## 5. Data written to the database

Each successful submit creates **one row** in `survey_responses` (see `db/init.sql` for column list). The backend may run `CREATE TABLE` / `ALTER TABLE … ADD COLUMN IF NOT EXISTS` on start for small schema evolution.

---

## 6. Configuration (database credentials and CORS)

- **Local API (no K8s):** `backend/.env` from [`.env.example`](.env.example) (run `npm start` with cwd `backend/` so **dotenv** loads it), or set `DB_HOST=localhost` for a local Postgres. See [`docs/STEP-BY-STEP-STACK-RUNBOOK.md`](docs/STEP-BY-STEP-STACK-RUNBOOK.md).
- **EKS / Helm:** credentials come from a **Kubernetes Secret** (created by the chart with `auth.password` or pre-created with `values-argo-cd.yaml`). Values must match **RDS** (from Terraform). **`backend.corsOrigins`** in `values.yaml` must include the **public** browser origin (ALB `http://` or your domain with `https://`).

---

## 7. Local Vite + API (optional dev)

| Mode | UI | API | How `/api` is reached |
|------|----|----|------------------------|
| **Vite + Node** | `npm run dev` in `frontend` on **5173** | `npm run start` in `backend` on **5000** | `frontend/vite.config.js` **proxies** `/api` to the API. |

---

## 8. Kubernetes on EKS (this repo)

The same three tiers run on **EKS**: **Ingress (ALB)** → **Service `frontend`** (ClusterIP) → Nginx+React; **Service `backend`** (ClusterIP) → Express; **RDS** is **outside** the cluster (private subnets). **Helm** chart: `helm/election-survey/`. **Terraform** provisions VPC, EKS, and RDS. Images are stored on **Docker Hub**. **Argo CD** (optional): **`ARGO-CD-SETUP-AND-ACCESS.md`**.

---

## Diagram maintenance

If you add routes or change deploy shape, update this file so docs stay accurate.
