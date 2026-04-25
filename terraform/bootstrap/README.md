# Bootstrap: S3 state bucket + DynamoDB state lock

Creates the **S3** bucket and **DynamoDB** table used by the main stack’s **remote backend** (see `../versions.tf` and `../backend.hcl.example`).

- **S3** stores `terraform.tfstate` (versioned, encrypted, not public).
- **DynamoDB** provides the **lock** that prevents concurrent `terraform apply` on the same state (standard Terraform + AWS pattern).

This folder uses **local** Terraform state on purpose, so you are not bootstrapping from the bucket you are about to create.

## Steps

1. Choose a **globally unique** `state_bucket_name` in `terraform.tfvars` (copy from `terraform.tfvars.example`).

2. `terraform init` then `terraform plan` / `terraform apply`.

3. Create `../backend.hcl` from `../backend.hcl.example` using the values from the apply output (see `terraform output`).

4. In **`../`**: `terraform init -backend-config=backend.hcl` (add `-migrate-state` if you already had a local state file in the main stack).

Do **not** point this bootstrap at an existing production state bucket without review.
