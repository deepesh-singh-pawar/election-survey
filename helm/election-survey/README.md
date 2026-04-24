# `election-survey` Helm chart

Use **`HELM-DETAILS-AND-FLOWS.md`** in the **repository root** for full documentation: every `values` key, commands, how Helm 3 works, and interview questions. For **Argo CD** (GitOps, UI, password), see **`ARGO-CD-SETUP-AND-ACCESS.md`**. GitOps uses **`values-argo-cd.yaml`** (no DB password in Git; use a pre-created Secret).

```bash
helm upgrade --install election-survey . -n election-survey --create-namespace \
  --set auth.password=your-password
```

Or from repo root: `scripts/helm-install.ps1` / `scripts/helm-install.sh`.
