# Terraform (AWS: VPC, EKS, RDS)

The **interview runbook** (data flow, ALB, LBC, Helm, CORS) is in **`../EKS-AND-TERRAFORM-ARCHITECTURE.md`**. The Helm chart defaults are in **`../helm/election-survey/values.yaml`**.

## Remote state (S3) and state lock (DynamoDB)

`versions.tf` declares a **backend `s3`**: the state file lives in an S3 object; **DynamoDB** is used for the **lock** (Terraform + AWS default pattern). Configuration is not hard-coded so you can use different accounts/regions.

1. **Bootstrap once** (this stack uses its **own** local `terraform.tfstate`—not the remote bucket it creates):
   - `cd bootstrap`
   - `cp terraform.tfvars.example terraform.tfvars` and set a **globally unique** `state_bucket_name`
   - `terraform init` → `terraform apply`

2. **Wire the main stack to S3**:
   - Copy `backend.hcl.example` to **`backend.hcl`** (this path is **gitignored**; account-specific)
   - Fill in `bucket`, `key`, `region`, `dynamodb_table`, `encrypt` to match the bootstrap apply output
   - `cd` to this directory:  
     `terraform init -backend-config=backend.hcl`  
   - If you already have a local `terraform.tfstate` here, add **`-migrate-state`** to upload it to the bucket the first time

3. **Local state only** (e.g. quick test without creating a bucket first):  
   `terraform init -backend=false`  
   No shared lock; avoid concurrent applies on the same state file.

**Files**

| File / folder | Role |
|---------------|------|
| `backend.hcl.example` | Template; copy to `backend.hcl` (not committed) |
| `bootstrap/` | Creates S3 bucket (versioning, encryption) + DynamoDB `LockID` table |

Do not commit `*.tfstate`, `terraform.tfvars`, or `backend.hcl`. Committing **`.terraform.lock.hcl`** in this directory is recommended.

**Note:** Container images are pushed to **Docker Hub** (`devopsbatch23012025/...`), not **ECR**. This module no longer creates ECR repositories. If an older state still tracks `aws_ecr_repository.*`, remove them from state after `terraform plan`, e.g. `terraform state rm aws_ecr_repository.backend aws_ecr_repository.frontend` (or let `terraform apply` handle destruction if you prefer to clean up real AWS ECR resources first).

## Variables and apply

```bash
cp terraform.tfvars.example terraform.tfvars   # optional
terraform plan
terraform apply
```
