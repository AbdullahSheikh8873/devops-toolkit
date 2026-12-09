locals {
  name_prefix = "${var.project}-${var.environment}"

  database_default_ports = {
    postgres          = 5432
    aurora-postgresql = 5432
    mysql             = 3306
    aurora-mysql      = 3306
    mariadb           = 3306
    sqlserver         = 1433
    oracle            = 1521
  }
  database_port = coalesce(var.database_port, local.database_default_ports[var.database_engine])

  # ALB: 80/443 from the allowed IPv4 and IPv6 ranges.
  alb_ingress = merge(
    # setproduct unifies element types to string, hence tonumber() on the port.
    { for pair in setproduct(["80", "443"], var.alb_ingress_cidrs_ipv4) : "${pair[0]}-${pair[1]}" => { port = tonumber(pair[0]), ipv4 = pair[1], ipv6 = null } },
    { for pair in setproduct(["80", "443"], var.alb_ingress_cidrs_ipv6) : "${pair[0]}-${pair[1]}" => { port = tonumber(pair[0]), ipv4 = null, ipv6 = pair[1] } },
  )

  app_ports = { for p in var.app_ports : tostring(p) => p }
}

# ---------------------------------------------------------------------------
# Security groups (rules are separate resources below)
# ---------------------------------------------------------------------------
resource "aws_security_group" "alb" {
  #checkov:skip=CKV2_AWS_5:Created here and attached by other folders (compute, networking, database) through the outputs.
  name        = "${local.name_prefix}-alb-sg"
  description = "Application Load Balancer: HTTP/HTTPS from the internet"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${local.name_prefix}-alb-sg"
    Tier = "alb"
  }
}

resource "aws_security_group" "app" {
  #checkov:skip=CKV2_AWS_5:Created here and attached by other folders (compute, networking, database) through the outputs.
  name        = "${local.name_prefix}-app-sg"
  description = "Web/app tier: traffic from the ALB only"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${local.name_prefix}-app-sg"
    Tier = "app"
  }
}

resource "aws_security_group" "bastion" {
  #checkov:skip=CKV2_AWS_5:Created here and attached by other folders (compute, networking, database) through the outputs.
  name        = "${local.name_prefix}-bastion-sg"
  description = "Bastion host: SSH from allowed CIDRs only"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${local.name_prefix}-bastion-sg"
    Tier = "bastion"
  }
}

resource "aws_security_group" "database" {
  #checkov:skip=CKV2_AWS_5:Created here and attached by other folders (compute, networking, database) through the outputs.
  name        = "${local.name_prefix}-database-sg"
  description = "Database (${var.database_engine}): port ${local.database_port} from the app tier only"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${local.name_prefix}-database-sg"
    Tier = "database"
  }
}

resource "aws_security_group" "redis" {
  #checkov:skip=CKV2_AWS_5:Created here and attached by other folders (compute, networking, database) through the outputs.
  name        = "${local.name_prefix}-redis-sg"
  description = "Redis/Valkey cache: port ${var.redis_port} from the app tier only"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${local.name_prefix}-redis-sg"
    Tier = "cache"
  }
}

resource "aws_security_group" "efs" {
  #checkov:skip=CKV2_AWS_5:Created here and attached by other folders (compute, networking, database) through the outputs.
  name        = "${local.name_prefix}-efs-sg"
  description = "EFS mount targets: NFS (2049) from the app tier only"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${local.name_prefix}-efs-sg"
    Tier = "storage"
  }
}

# ---------------------------------------------------------------------------
# ALB rules
# ---------------------------------------------------------------------------
resource "aws_vpc_security_group_ingress_rule" "alb_http_https" {
  #checkov:skip=CKV_AWS_260:Public 80/443 on an internet-facing load balancer is intended (HTTP redirects to HTTPS).
  for_each = local.alb_ingress

  security_group_id = aws_security_group.alb.id
  description       = each.value.port == 443 ? "HTTPS from the internet" : "HTTP from the internet (redirected to HTTPS)"
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
  cidr_ipv4         = each.value.ipv4
  cidr_ipv6         = each.value.ipv6
}

resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  for_each = local.app_ports

  security_group_id            = aws_security_group.alb.id
  description                  = "To the app tier on ${each.value}"
  ip_protocol                  = "tcp"
  from_port                    = each.value
  to_port                      = each.value
  referenced_security_group_id = aws_security_group.app.id
}

# ---------------------------------------------------------------------------
# App rules
# ---------------------------------------------------------------------------
resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  for_each = local.app_ports

  security_group_id            = aws_security_group.app.id
  description                  = "From the ALB on ${each.value}"
  ip_protocol                  = "tcp"
  from_port                    = each.value
  to_port                      = each.value
  referenced_security_group_id = aws_security_group.alb.id
}

resource "aws_vpc_security_group_ingress_rule" "app_ssh_from_bastion" {
  #checkov:skip=CKV_AWS_24:Source is the bastion security group (referenced_security_group_id), not 0.0.0.0/0.
  count = var.allow_ssh_from_bastion ? 1 : 0

  security_group_id            = aws_security_group.app.id
  description                  = "SSH from the bastion"
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
  referenced_security_group_id = aws_security_group.bastion.id
}

resource "aws_vpc_security_group_egress_rule" "app_all" {
  #checkov:skip=CKV_AWS_382:App instances need outbound access for updates and APIs; narrow app_egress_cidrs_ipv4 in production.
  for_each = toset(var.app_egress_cidrs_ipv4)

  security_group_id = aws_security_group.app.id
  description       = "Outbound to ${each.value}"
  ip_protocol       = "-1"
  cidr_ipv4         = each.value
}

# ---------------------------------------------------------------------------
# Bastion rules
# ---------------------------------------------------------------------------
resource "aws_vpc_security_group_ingress_rule" "bastion_ssh" {
  for_each = toset(var.ssh_allowed_cidrs)

  security_group_id = aws_security_group.bastion.id
  description       = "SSH from ${each.value}"
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_egress_rule" "bastion_all" {
  #checkov:skip=CKV_AWS_382:The bastion must reach private hosts and package mirrors; narrow app_egress_cidrs_ipv4 in production.
  for_each = toset(var.app_egress_cidrs_ipv4)

  security_group_id = aws_security_group.bastion.id
  description       = "Outbound to ${each.value}"
  ip_protocol       = "-1"
  cidr_ipv4         = each.value
}

# ---------------------------------------------------------------------------
# Data tier rules: ingress from the app tier only, no egress rules at all
# (security groups are stateful, replies are always allowed).
# ---------------------------------------------------------------------------
resource "aws_vpc_security_group_ingress_rule" "database_from_app" {
  security_group_id            = aws_security_group.database.id
  description                  = "${var.database_engine} from the app tier"
  ip_protocol                  = "tcp"
  from_port                    = local.database_port
  to_port                      = local.database_port
  referenced_security_group_id = aws_security_group.app.id
}

resource "aws_vpc_security_group_ingress_rule" "redis_from_app" {
  security_group_id            = aws_security_group.redis.id
  description                  = "Redis/Valkey from the app tier"
  ip_protocol                  = "tcp"
  from_port                    = var.redis_port
  to_port                      = var.redis_port
  referenced_security_group_id = aws_security_group.app.id
}

resource "aws_vpc_security_group_ingress_rule" "efs_from_app" {
  security_group_id            = aws_security_group.efs.id
  description                  = "NFS from the app tier"
  ip_protocol                  = "tcp"
  from_port                    = 2049
  to_port                      = 2049
  referenced_security_group_id = aws_security_group.app.id
}
