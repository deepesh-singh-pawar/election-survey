# `election-survey` Helm chart

Use **`HELM-DETAILS-AND-FLOWS.md`** in the **repository root** for full documentation: every `values` key, commands, how Helm 3 works, and interview questions.

```bash
helm upgrade --install election-survey . -n election-survey --create-namespace \
  --set auth.password=your-password
```

Or from repo root: `scripts/helm-install.ps1` / `scripts/helm-install.sh`.
