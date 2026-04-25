output "state_bucket_id" {
  value = aws_s3_bucket.tfstate.id
}

output "dynamodb_table_name" {
  value = aws_dynamodb_table.tf_lock.name
}

output "region" {
  value = var.aws_region
}

output "next_steps" {
  value = <<-EOT
    1) Copy ../backend.hcl.example to ../backend.hcl and set:
         bucket         = "${aws_s3_bucket.tfstate.id}"
         key            = "prod/terraform.tfstate"   (or your chosen path)
         region         = "${var.aws_region}"
         encrypt        = true
         dynamodb_table = "${aws_dynamodb_table.tf_lock.name}"
    2) cd .. && terraform init -backend-config=backend.hcl
    3) If you had a local .tfstate to migrate, use: terraform init -backend-config=backend.hcl -migrate-state
  EOT
}
