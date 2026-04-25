module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.0"

  cluster_name    = var.project_name
  cluster_version = var.cluster_version

  enable_cluster_creator_admin_permissions = true

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  cluster_endpoint_public_access  = true
  cluster_endpoint_private_access = true
  # Restrict CIDRs in real prod (your office / VPN) — open for interview demo only.
  # cluster_endpoint_public_access_cidrs = ["0.0.0.0/0"]  # default
  enable_irsa = true

  eks_managed_node_groups = {
    main = {
      name         = "${var.project_name}-mng"
      min_size     = var.node_min_size
      max_size     = var.node_max_size
      desired_size = var.node_desired_size
      instance_types = var.node_instance_types
    }
  }

  tags = local.tags
}
