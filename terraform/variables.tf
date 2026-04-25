variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "aws_region" {
  type        = string
  description = "AWS region (EKS and RDS)."
  default     = "ap-south-1"
}

variable "project_name" {
  type        = string
  description = "Name prefix for VPC, cluster, and related resources (must be DNS/label safe)."
  default     = "election-survey"
}

variable "cluster_version" {
  type        = string
  description = "EKS control plane and managed node group Kubernetes version."
  default     = "1.30"
}

variable "node_instance_types" {
  type        = list(string)
  description = "EKS managed node group instance types."
  default     = ["t3.medium"]
}

variable "node_desired_size" {
  type        = number
  description = "Initial/desired number of worker nodes (must be between min and max)."
  default     = 2
}

variable "node_min_size" {
  type = number
  # Min 1 for test; for interview HA, use 2+ across 2+ AZs.
  default     = 1
}

variable "node_max_size" {
  type    = number
  default = 4
}

variable "rds_instance_class" {
  type        = string
  description = "RDS instance class. db.t3.micro is Free Tier eligible in some accounts/regions; verify for yours."
  default     = "db.t3.micro"
}

variable "rds_allocated_storage_gb" {
  type    = number
  default = 20
}

variable "rds_engine_version" {
  type    = string
  default = "16"
}

variable "rds_db_name" {
  type        = string
  description = "Initial PostgreSQL database name (matches app expectations)."
  default     = "election_survey"
}

variable "rds_master_username" {
  type        = string
  description = "Master username for the RDS instance (app uses the same in Helm auth.username)."
  default     = "survey"
}

variable "rds_publicly_accessible" {
  type        = bool
  description = "Set false: DB only from VPC; EKS nodes reach it via private networking."
  default     = false
}

variable "skip_rds_final_snapshot" {
  type        = bool
  description = "Set true to destroy DB quickly in labs; set false in production (creates final snapshot on destroy)."
  default     = true
}

variable "common_tags" {
  type        = map(string)
  description = "Tags for all created resources (cost, ownership)."
  default     = {}
}
