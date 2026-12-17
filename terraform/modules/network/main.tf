locals {
  # 10.15.0.0/16 -> /24 per subnet
  public_cidrs = [for i in [0, 1] : cidrsubnet(var.vpc_cidr, 8, i)]   # 10.15.0.0/24  10.15.1.0/24
  app_cidrs    = [for i in [10, 11] : cidrsubnet(var.vpc_cidr, 8, i)] # 10.15.10.0/24 10.15.11.0/24
  db_cidrs     = [for i in [20, 21] : cidrsubnet(var.vpc_cidr, 8, i)] # 10.15.20.0/24 10.15.21.0/24
  use_gw       = var.nat_type == "gateway"
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.prefix}-vpc" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.prefix}-igw" }
}

resource "aws_subnet" "public" {
  count                   = 2
  vpc_id                  = aws_vpc.this.id
  cidr_block              = local.public_cidrs[count.index]
  availability_zone       = var.azs[count.index]
  map_public_ip_on_launch = false
  tags                    = { Name = "${var.prefix}-public-${count.index == 0 ? "a" : "b"}", Tier = "public" }
}
resource "aws_subnet" "app" {
  count             = 2
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.app_cidrs[count.index]
  availability_zone = var.azs[count.index]
  tags              = { Name = "${var.prefix}-app-${count.index == 0 ? "a" : "b"}", Tier = "app" }
}
resource "aws_subnet" "db" {
  count             = 2
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.db_cidrs[count.index]
  availability_zone = var.azs[count.index]
  tags              = { Name = "${var.prefix}-db-${count.index == 0 ? "a" : "b"}", Tier = "db" }
}

# ---- one NAT for both zones (ADR 0001) ----
resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${var.prefix}-nat-eip" }
}
resource "aws_nat_gateway" "this" {
  count         = local.use_gw ? 1 : 0
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id
  tags          = { Name = "${var.prefix}-natgw" }
  depends_on    = [aws_internet_gateway.this]
}
resource "aws_instance" "nat" {
  count                       = local.use_gw ? 0 : 1
  ami                         = var.ami_id
  instance_type               = "t3.nano"
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.nat.id]
  iam_instance_profile        = var.profile
  source_dest_check           = false
  associate_public_ip_address = true
  user_data                   = file("${path.module}/../../../scripts/nat.sh")
  metadata_options {
    http_tokens = "required"
  }
  root_block_device {
    encrypted   = true
    volume_size = 8
    volume_type = "gp3"
  }
  tags = { Name = "${var.prefix}-nat" }
}
resource "aws_eip_association" "nat" {
  count         = local.use_gw ? 0 : 1
  instance_id   = aws_instance.nat[0].id
  allocation_id = aws_eip.nat.id
}

# ---- route tables ----
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
  tags = { Name = "${var.prefix}-rt-public" }
}
resource "aws_route_table" "app" {
  vpc_id = aws_vpc.this.id
  route {
    cidr_block           = "0.0.0.0/0"
    nat_gateway_id       = local.use_gw ? aws_nat_gateway.this[0].id : null
    network_interface_id = local.use_gw ? null : aws_instance.nat[0].primary_network_interface_id
  }
  tags = { Name = "${var.prefix}-rt-app" }
}
resource "aws_route_table" "db" {
  vpc_id = aws_vpc.this.id
  route {
    cidr_block           = "0.0.0.0/0"
    nat_gateway_id       = local.use_gw ? aws_nat_gateway.this[0].id : null
    network_interface_id = local.use_gw ? null : aws_instance.nat[0].primary_network_interface_id
  }
  tags = { Name = "${var.prefix}-rt-db" }
}
resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}
resource "aws_route_table_association" "app" {
  count          = 2
  subnet_id      = aws_subnet.app[count.index].id
  route_table_id = aws_route_table.app.id
}
resource "aws_route_table_association" "db" {
  count          = 2
  subnet_id      = aws_subnet.db[count.index].id
  route_table_id = aws_route_table.db.id
}

# free gateway endpoint: S3 traffic (backups, attachments) skips the NAT
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${data.aws_region.current.name}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.app.id, aws_route_table.db.id]
  tags              = { Name = "${var.prefix}-vpce-s3" }
}
data "aws_region" "current" {}

# ---- security groups: chained by SG reference, not by CIDR ----
resource "aws_security_group" "alb" {
  name        = "${var.prefix}-sg-alb"
  description = "ALB: internet 80/443 only"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.prefix}-sg-alb" }
}
resource "aws_security_group" "app" {
  name        = "${var.prefix}-sg-app"
  description = "k3s nodes: ALB + self (cluster traffic)"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.prefix}-sg-app" }
}
resource "aws_security_group" "db" {
  name        = "${var.prefix}-sg-db"
  description = "MySQL: app tier + replication peer only"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.prefix}-sg-db" }
}
resource "aws_security_group" "nat" {
  name        = "${var.prefix}-sg-nat"
  description = "NAT instance: private tiers only"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.prefix}-sg-nat" }
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  description       = "internet http (redirects to https)"
}
resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  description       = "internet https"
}
resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 30080
  to_port                      = 30080
  description                  = "to Traefik NodePort"
}

resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 30080
  to_port                      = 30080
  description                  = "ALB to Traefik NodePort"
}
resource "aws_vpc_security_group_ingress_rule" "app_self" {
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "-1"
  description                  = "k3s: API 6443, flannel vxlan 8472/udp, kubelet 10250, pod traffic"
}
resource "aws_vpc_security_group_egress_rule" "app_tcp_80" {
  security_group_id = aws_security_group.app.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  description       = "Package mirrors"
}
resource "aws_vpc_security_group_egress_rule" "app_tcp_443" {
  security_group_id = aws_security_group.app.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  description       = "HTTPS for AWS APIs and package downloads"
}
resource "aws_vpc_security_group_egress_rule" "app_mysql" {
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.db.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
  description                  = "MySQL to database tier"
}
resource "aws_vpc_security_group_egress_rule" "app_cluster" {
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "-1"
  description                  = "Internal k3s traffic between nodes"
}

resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.db.id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
  description                  = "MySQL from app tier only"
}
resource "aws_vpc_security_group_ingress_rule" "db_self" {
  security_group_id            = aws_security_group.db.id
  referenced_security_group_id = aws_security_group.db.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
  description                  = "async binlog replication between primary and replica"
}
resource "aws_vpc_security_group_egress_rule" "db_tcp_80" {
  security_group_id = aws_security_group.db.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  description       = "Package mirrors"
}
resource "aws_vpc_security_group_egress_rule" "db_tcp_443" {
  security_group_id = aws_security_group.db.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  description       = "HTTPS for AWS APIs and package downloads"
}
resource "aws_vpc_security_group_egress_rule" "db_mysql" {
  security_group_id            = aws_security_group.db.id
  referenced_security_group_id = aws_security_group.db.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
  description                  = "MySQL to database tier"
}

resource "aws_vpc_security_group_ingress_rule" "nat_from_app" {
  security_group_id            = aws_security_group.nat.id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "-1"
  description                  = "app tier egress"
}
resource "aws_vpc_security_group_ingress_rule" "nat_from_db" {
  security_group_id            = aws_security_group.nat.id
  referenced_security_group_id = aws_security_group.db.id
  ip_protocol                  = "-1"
  description                  = "db tier egress"
}
resource "aws_vpc_security_group_egress_rule" "nat_tcp_80" {
  security_group_id = aws_security_group.nat.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  description       = "Package mirrors"
}
resource "aws_vpc_security_group_egress_rule" "nat_tcp_443" {
  security_group_id = aws_security_group.nat.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  description       = "HTTPS for AWS APIs and package downloads"
}

# ---- second layer: NACL on the DB subnets (stateless) ----
resource "aws_network_acl" "db" {
  vpc_id     = aws_vpc.this.id
  subnet_ids = aws_subnet.db[*].id
  tags       = { Name = "${var.prefix}-nacl-db" }
}
locals {
  nacl_in = concat(
    [for i, c in local.app_cidrs : { n = 100 + i, cidr = c, from = 3306, to = 3306, why = "app tier -> mysql" }],
    [for i, c in local.db_cidrs : { n = 110 + i, cidr = c, from = 3306, to = 3306, why = "replication" }],
    [{ n = 130, cidr = var.vpc_cidr, from = 1024, to = 65535, why = "return traffic inside VPC" }],
    [{ n = 140, cidr = "0.0.0.0/0", from = 1024, to = 65535, why = "return traffic of NAT egress (SG still blocks unsolicited)" }],
  )
  nacl_out = concat(
    [for i, c in local.app_cidrs : { n = 100 + i, cidr = c, from = 1024, to = 65535, why = "replies to app tier" }],
    [for i, c in local.db_cidrs : { n = 110 + i, cidr = c, from = 3306, to = 3306, why = "replication / failover" }],
    [for i, c in local.db_cidrs : { n = 120 + i, cidr = c, from = 1024, to = 65535, why = "replies to peer" }],
    [{ n = 140, cidr = "0.0.0.0/0", from = 443, to = 443, why = "SSM, S3, ECR, CloudWatch" }],
    [{ n = 150, cidr = "0.0.0.0/0", from = 80, to = 80, why = "apt mirrors" }],
    [{ n = 160, cidr = var.vpc_cidr, from = 53, to = 53, why = "VPC DNS (tcp)" }],
  )
}
resource "aws_network_acl_rule" "in" {
  for_each       = { for r in local.nacl_in : tostring(r.n) => r }
  network_acl_id = aws_network_acl.db.id
  rule_number    = each.value.n
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = each.value.cidr
  from_port      = each.value.from
  to_port        = each.value.to
}
resource "aws_network_acl_rule" "out" {
  for_each       = { for r in local.nacl_out : tostring(r.n) => r }
  network_acl_id = aws_network_acl.db.id
  rule_number    = each.value.n
  egress         = true
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = each.value.cidr
  from_port      = each.value.from
  to_port        = each.value.to
}
resource "aws_network_acl_rule" "out_dns_udp" {
  network_acl_id = aws_network_acl.db.id
  rule_number    = 170
  egress         = true
  protocol       = "udp"
  rule_action    = "allow"
  cidr_block     = var.vpc_cidr
  from_port      = 53
  to_port        = 53
}
