resource "random_password" "rds" {
  length  = 32
  special = false
}

resource "aws_security_group" "rds" {
  name        = "${var.project_name}-rds"
  description = "RDS PostgreSQL; allow EKS nodes"
  vpc_id      = module.vpc.vpc_id
  tags        = local.tags
}

# Allow the EKS node security group to reach PostgreSQL
resource "aws_vpc_security_group_ingress_rule" "rds_from_eks_nodes" {
  security_group_id            = aws_security_group.rds.id
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
  description                  = "Postgres from EKS worker nodes"
  referenced_security_group_id = module.eks.node_security_group_id
  depends_on                   = [module.eks]
}

resource "aws_db_subnet_group" "app" {
  name       = "${var.project_name}-rds"
  subnet_ids = module.vpc.private_subnets
  tags       = local.tags
}

resource "aws_db_instance" "app" {
  identifier     = replace("${var.project_name}-pg", "_", "-")
  engine         = "postgres"
  engine_version = var.rds_engine_version
  instance_class = var.rds_instance_class
  # Free tier / min storage often 20 GiB gp2/gp3
  allocated_storage = var.rds_allocated_storage_gb
  storage_type      = "gp3"

  db_name  = var.rds_db_name
  username = var.rds_master_username
  password = random_password.rds.result

  db_subnet_group_name   = aws_db_subnet_group.app.name
  vpc_security_group_ids  = [aws_security_group.rds.id]
  publicly_accessible     = var.rds_publicly_accessible
  skip_final_snapshot     = var.skip_rds_final_snapshot
  apply_immediately       = true
  backup_retention_period = 0
  # Single-AZ; multi_az for production DR

  tags = local.tags

  depends_on = [module.eks, aws_vpc_security_group_ingress_rule.rds_from_eks_nodes]
}
