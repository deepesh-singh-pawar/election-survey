variable "aws_region" {
  type    = string
  default = "ap-south-1"
}

variable "state_bucket_name" {
  type        = string
  description = "Globally unique S3 bucket name for Terraform state (must be DNS-name compliant)."
}

variable "dynamodb_table_name" {
  type        = string
  description = "DynamoDB table name for Terraform S3 state locking (LockID primary key)."
  default     = "terraform-locks-election-survey"
}

variable "common_tags" {
  type    = map(string)
  default = {}
}

variable "force_destroy_state_bucket" {
  type        = bool
  description = "If true, allows terraform destroy to empty/delete the state bucket. Use only in dev/lab."
  default     = false
}
