# `election-survey` Helm chart

Use **`HELM-DETAILS-AND-FLOWS.md`** in the **repository root** for chart layout and `values` keys. For **Argo CD** (GitOps), see **`ARGO-CD-SETUP-AND-ACCESS.md`**. GitOps uses **`values-argo-cd.yaml`** (no DB password in Git; pre-create the Secret). For **Terraform (VPC, EKS, RDS)**, **Docker Hub** push, and **ALB**, see **`EKS-AND-TERRAFORM-ARCHITECTURE.md`**. From repo root: **`scripts/eks-helm-deploy.ps1`** / **`scripts/eks-helm-deploy.sh`** (user **`devopsbatch23012025`** by default).

```bash
helm upgrade --install election-survey . -n election-survey --create-namespace \
  -f values.yaml --set auth.password=your-password
```
