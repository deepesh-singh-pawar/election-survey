output "region" {
  value = var.aws_region
}

output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_endpoint" {
  value     = module.eks.cluster_endpoint
  sensitive = true
}

output "oidc_issuer_url" {
  value = module.eks.cluster_oidc_issuer_url
}

output "configure_kubectl" {
  value = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks.cluster_name}"
}

output "rds_address" {
  value     = aws_db_instance.app.address
  sensitive = false
}

output "rds_port" {
  value = aws_db_instance.app.port
}

output "rds_database_name" {
  value = aws_db_instance.app.db_name
}

output "rds_master_username" {
  value     = var.rds_master_username
  sensitive = false
}

# Use only in secure context (state contains this; prefer kubernetes Secret + external secrets in prod)
output "rds_master_password" {
  value     = random_password.rds.result
  sensitive = true
}

output "vpc_id" {
  value = module.vpc.vpc_id
}

output "node_security_group_id" {
  value = module.eks.node_security_group_id
}

output "suggested_helm_set" {
  description = "Helm flags; full flow in EKS-AND-TERRAFORM-ARCHITECTURE.md and scripts/eks-helm-deploy.*"
  value = "See: EKS-AND-TERRAFORM-ARCHITECTURE.md, scripts/eks-helm-deploy.sh, helm/election-survey/values.yaml"
}
