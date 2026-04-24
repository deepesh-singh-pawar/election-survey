# Argo CD — setup, access, password, and how it fits this project

This document explains **what Argo CD is**, how it is **installed** in this repo, how to **open the UI** and get the **admin password**, how the **Application** deploys the **Helm chart**, and how that connects to **Kind**, **Helm**, and **Git**. For raw Helm without Argo, see **`HELM-DETAILS-AND-FLOWS.md`**. For cluster traffic (Nginx → API → DB), see **`KIND-CLUSTER-AND-TRAFFIC.md`**.

---

## 1. What Argo CD is (in one page)

**Argo CD** is a **declarative, GitOps** continuous delivery tool for Kubernetes. It:

- Watches a **Git** repository (or a Helm **chart in Git**).
- **Compares** the desired state in Git to what is **running** in the cluster.
- **Syncs** (applies) Kubernetes manifests or **Helm** releases so the cluster matches Git (when you turn on automation or click **Sync**).

**Helm in Argo CD:** you point an **Application** at a path that contains a `Chart.yaml` (our **`helm/election-survey/`**). Argo runs **Helm template** in the **Argo** controller (or equivalent) and applies the result—**values** are merged from `valueFiles` in the Application spec.

**You still need a Git remote** for a real GitOps loop: Argo **does not** pull from a folder on your laptop unless you use a **sidecar** or in-cluster **Gitea** / **Git** server. The provided **`argocd/application-election-survey.yaml`** uses a placeholder `repoURL` you must set to your **GitHub / GitLab** URL (or make the repo public and use HTTPS).

```mermaid
flowchart LR
  Git[Git remote] -->|clone / pull| Argo[Argo CD]
  Argo -->|Helm template + apply| K8s[Kubernetes API]
  K8s -->|Pods, Services, ...| App[Your workloads]
```

---

## 2. What we added in this repository

| Path | Purpose |
|------|--------|
| `argocd/application-election-survey.yaml` | **Argo CD Application** CR: source = this repo’s helm chart, `valueFiles` = `values.yaml` + **`values-argo-cd.yaml`**, destination namespace `election-survey`. |
| `helm/election-survey/values-argo-cd.yaml` | **GitOps-friendly** overrides: no password in chart—**`auth.createSecret: false`** and **`auth.existingSecret: election-survey-secrets`**. You create that Secret in the cluster yourself (or use Sealed Secrets, External Secrets, etc., later). |
| `scripts/install-argocd-kind.ps1` | **Installs** upstream Argo CD (pinned version) into namespace `argocd` and **prints the initial admin password** (if the secret exists). |
| `scripts/install-argocd-kind.sh` | Same for Bash (Linux / macOS / WSL / Git Bash). |
| `ARGO-CD-SETUP-AND-ACCESS.md` | This file. |

**Not** in Git: your **Argo `repoURL`**, your **DB password** (goes into a **Kubernetes Secret**, not `values-argo-cd.yaml`).

---

## 3. Install Argo CD on your cluster (e.g. Kind)

**Prereqs:** `kubectl` context points to the right cluster. **Kind** has enough **CPU/RAM** in Docker (Argo is several pods; 4GB+ for Docker is a reasonable starting point).

From the **repository root**:

**PowerShell**

```powershell
.\scripts\install-argocd-kind.ps1
```

**Bash**

```bash
chmod +x scripts/install-argocd-kind.sh
./scripts/install-argocd-kind.sh
```

The script:

1. Creates namespace **`argocd`**.
2. Applies the **official** Argo CD `install.yaml` for version **`v2.12.3`** (change `$ArgoVersion` in the script if you need another release).
3. Waits for **`argocd-server`** to become **Ready**.

To **pin a different** Argo version, set env **`ARGOCD_VERSION`** (bash) or edit **`$ArgoVersion`** in the PowerShell script, then use the same tag in the manifest URL on Argo’s GitHub:  
`https://raw.githubusercontent.com/argoproj/argo-cd/<version>/manifests/install.yaml`

---

## 4. Get the Argo CD **admin** password (initial)

The first-time **admin** password is stored in a **Secret** created by the install:

**Linux / macOS / WSL / Git Bash**

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
echo
```

**PowerShell**

```powershell
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | ForEach-Object {
  [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($_))
}
```

- **Username** is always **`admin`** (until you change the auth config).
- If the secret is **not found yet**, wait 1–2 minutes and retry (pods still starting), or re-run the install script after it finishes.
- **After** you log in the first time, you should **change** the admin password (Argo CD settings or `argocd account update-password`) and you may **delete** the initial secret:  
  `kubectl -n argocd delete secret argocd-initial-admin-secret` (optional; it is often removed after first use in production practices).

**Security note:** this password is only for **local / lab** use unless you add **SSO**, **OIDC**, or other auth in front of Argo. Do not expose the Argo **Service** to the public internet without **TLS** and **strong** auth.

---

## 5. How to access the Argo CD **web UI**

The default **install** exposes `argocd-server` on **port 443** in the `argocd` namespace. The usual **local** method is **port-forward** (no Ingress / LoadBalancer required):

**Start** (keep this terminal open):

```bash
kubectl -n argocd port-forward svc/argocd-server 8080:443
```

Then open a browser:

- **URL:** `https://localhost:8080`
- **User:** `admin`
- **Password:** from **Section 4**

The browser will warn about a **self-signed** certificate—**Advanced → proceed** (local dev only).

**Why 8080:443?** Your laptop’s **8080** is forwarded to the service’s **443** (HTTPS). If 8080 is busy, use e.g. **9443:443** and open `https://localhost:9443`.

**Optional: Argo CD CLI**

```bash
# After logging in the UI to change password, or with initial password:
argocd login localhost:8080 --username admin --insecure
```

(Install the `argocd` binary from [Argo CD releases](https://github.com/argoproj/argo-cd/releases).)

**Optional: NodePort / Ingress** (not in this repo by default)

- You can change `argocd-server` to **NodePort** or add an **Ingress** and document your own host/dns. For **Kind**, you can add `extraPortMappings` in `k8s/kind-config.yaml` and patch the Service; that is an advanced, environment-specific change.

---

## 6. Register the **Git** repository in Argo CD (if private)

If your repo is **private**, Argo must clone with credentials.

**CLI example** (HTTPS + token):

```bash
argocd repo add https://github.com/<org>/election-survey.git \
  --username <user-or-token-name> --password <github-pat>
```

**UI:** **Settings → Repositories → Connect repo**

For a **public** repository, you can skip this and only fix **`spec.source.repoURL`** in `argocd/application-election-survey.yaml` to the real **HTTPS** URL, then `kubectl apply -f argocd/application-election-survey.yaml`.

---

## 7. Create the **application** (deploy this project’s Helm chart)

1. **Edit** `argocd/application-election-survey.yaml` and set:

   ```yaml
   spec:
     source:
       repoURL: https://github.com/<your-username-or-org>/election-survey.git
   ```

2. **Push** this repository to that remote (or fork and push there).

3. **Create the DB secret** in the **target** namespace (Argo will create the namespace if needed because of `CreateNamespace=true`):

   ```bash
   kubectl create namespace election-survey --dry-run=client -o yaml | kubectl apply -f -
   kubectl -n election-survey create secret generic election-survey-secrets \
     --from-literal=DB_NAME=election_survey \
     --from-literal=DB_USER=survey \
     --from-literal=DB_PASSWORD='choose-a-strong-password'
   ```

   This matches **`values-argo-cd.yaml`**: it expects **`auth.existingSecret: election-survey-secrets`**.

4. **Apply** the Application (Argo must be running):

   ```bash
   kubectl apply -f argocd/application-election-survey.yaml
   ```

5. In the **Argo CD UI** (or `argocd app sync election-survey`), run **Sync** if auto-sync is off. With **`syncPolicy.automated`** in the file, Argo will try to **sync** on its own when Git changes.

**Images:** the chart still defaults to **`imagePullPolicy: Never`** and tags like **`local`** (for `kind load`). If Argo runs on a **clean** node without those images, **Pods will fail** until you either:

- run **`kind load docker-image ...`** (local dev), or  
- **push** images to a **registry** and set **`backend.image` / `frontend.image`** in a **separate** values file referenced by the Application (or override in the UI), and set **`pullPolicy: IfNotPresent`**.

For **production GitOps**, use a **CI pipeline** (GitHub Actions, etc.) that **builds, pushes**, and then **bumps** the image tag in Git; Argo syncs the new tag.

---

## 8. How this runs “under the hood” (Argo + Helm + this chart)

1. The **Argo CD Application** controller sees the **Application** object in namespace **`argocd`**.
2. It **clones** `spec.source.repoURL` at `targetRevision` (e.g. **HEAD**).
3. It treats **`path: helm/election-survey`** as a **Helm chart** (because **`Chart.yaml`** exists).
4. It merges **Helm values** in order: **`values.yaml`** then **`values-argo-cd.yaml`** (per `valueFiles` in the Application spec).
5. It runs **Helm template** (roughly the same as `helm template` on your machine) and **applies** the resulting YAML to the **destination** cluster (`https://kubernetes.default.svc` = same cluster) and **namespace** `election-survey`.
6. The **workloads** (StatefulSet, Deployments, Services, etc.) are the same as in **`HELM-DETAILS-AND-FLOWS.md`**; only the **delivery** mechanism (Git + Argo) is different from running **`helm upgrade` by hand**.

```mermaid
sequenceDiagram
  participant G as Git
  participant A as Argo CD
  participant H as Helm (in controller)
  participant K as Kubernetes
  G->>A: fetch chart + values
  A->>H: render chart + valueFiles
  H->>K: apply manifests
  K->>K: run Pods (frontend, backend, postgres)
```

---

## 9. Application spec highlights (this repo)

| Field | Meaning |
|--------|--------|
| `metadata.namespace: argocd` | The **Application** resource itself lives in **`argocd`**. |
| `spec.destination.namespace: election-survey` | **Workloads** are created in **`election-survey`**. |
| `spec.source.path` | Path **inside the repo** to the chart. |
| `spec.source.helm.valueFiles` | `values.yaml` + **`values-argo-cd.yaml`**. |
| `syncPolicy.automated` | **Auto sync** + **prune** + **selfHeal** (tune in production as needed). |
| `CreateNamespace: true` | Argo will create **`election-survey`** if missing. |
| `finalizer` | Helps **cascade** cleanup when you delete the Application (configurable). |

---

## 10. Troubleshooting

| Symptom | What to check |
|--------|----------------|
| **Argo UI** will not load | `kubectl -n argocd get pods`; **port-forward** is running; use **https** and the right local port. |
| **Repository** is “Failed” in Argo | **Private** repo without **credentials**; add repo in Argo; **repoURL** typo. |
| **Sync** fails on Helm | Run **`helm template . -f values.yaml -f values-argo-cd.yaml`** inside `helm/election-survey` to reproduce. With **`auth.existingSecret`**, you do **not** need `auth.password` in Helm; the Secret must exist in the target namespace. |
| **ImagePullBackOff** for app images | **No** `local` image on node—**load** with Kind or use a **registry** in values. |
| **OutOfSync** after manual `kubectl` edit | **SelfHeal** will revert to Git; change Git or disable selfHeal. |

---

## 11. Interview questions — GitOps and Argo CD (with answer outlines)

1. **What is GitOps, and how does Argo CD implement it?**  
   *Outline:* **Desired state in Git**; **operators** reconcile cluster to Git; Argo **diffs** and **syncs**; **rollback** = revert a Git commit *or* sync to an older revision.

2. **Argo CD vs Jenkins / GitLab CI for deploys?**  
   *Outline:* Argo is **pull-based** and **declarative**; CI often **push-based**; many teams use **CI to build** images, **Argo to deploy** from manifest/chart changes; reduces kube credentials in CI in ideal setups.

3. **What is the difference between an Application and an AppProject?**  
   *Outline:* **Project** = **tenancy and RBAC** (which repos, which clusters, what resources). **Application** = one **deployment** unit linked to a **source** and **destination**.

4. **Helm in Argo: where do values come from?**  
   *Outline:* `helm.valueFiles` in the spec, or **UI parameters**, or **Kustomize** wrapping Helm in some patterns; **secrets** should not be in plain Git—**External Secrets**, **SOPS**, **Sealed Secrets**, or **init** from vault.

5. **What happens if someone `kubectl apply`’s a change on the cluster but Git is unchanged?**  
   *Outline:* with **selfHeal: true**, Argo **reverts** to Git; with **selfHeal: false**, **OutOfSync** until someone syncs or merges; teaches **immutability** and **source of truth**.

6. **How do you pass database passwords in a secure GitOps flow?**  
   *Outline:* this repo’s **`values-argo-cd.yaml`** + **Kubernetes Secret** (out-of-band or from a **sealed/secret** operator), not plain text in the chart values committed to a public repo.

7. **What is a “app of apps” pattern?**  
   *Outline:* a root **Application** that points to a repo of other **Application** YAMLs; used to **bootstrap** a cluster with many Argo **Applications**.

---

## 12. See also

| File | Content |
|------|--------|
| `HELM-DETAILS-AND-FLOWS.md` | All Helm `values`, commands, Helm 3 behavior. |
| `KIND-CLUSTER-AND-TRAFFIC.md` | Node layout, `localhost:30081`, traffic to DB. |
| `helm/election-survey/values-argo-cd.yaml` | **No password**; references existing **Secret** name. |

*Update `install-argocd-kind` scripts and `v2.12.3` pin when you standardize on a new Argo CD version.*
