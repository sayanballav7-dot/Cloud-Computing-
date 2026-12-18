# Every ingress rule below is generated from security/rules.yaml.
# To change one: edit rules.yaml -> Pull Request -> security pipeline applies it.

resource "aws_security_group" "alb" {
  name        = "${local.name}-alb"
  description = "ALB - ingress from rules.yaml public section"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${local.name}-alb" }
}

resource "aws_vpc_security_group_ingress_rule" "alb" {
  for_each          = local.public_rules
  security_group_id = aws_security_group.alb.id
  ip_protocol       = each.value.protocol
  from_port         = each.value.from
  to_port           = each.value.to
  cidr_ipv4         = each.value.cidr
  description       = each.value.description
  tags              = { Name = each.key, Source = "security/rules.yaml" }
}

resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  security_group_id            = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
  referenced_security_group_id = aws_security_group.app.id
  description                  = "ALB to app instances"
}

resource "aws_security_group" "app" {
  name        = "${local.name}-app"
  description = "EC2 app instances - ALB plus rules.yaml aws_private section"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${local.name}-app" }
}

resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
  referenced_security_group_id = aws_security_group.alb.id
  description                  = "App port from the ALB only"
}

resource "aws_vpc_security_group_ingress_rule" "app" {
  for_each          = local.aws_private_rules
  security_group_id = aws_security_group.app.id
  ip_protocol       = each.value.protocol
  from_port         = each.value.from
  to_port           = each.value.to
  cidr_ipv4         = each.value.cidr
  description       = each.value.description
  tags              = { Name = each.key, Source = "security/rules.yaml" }
}

# Instances need outbound HTTPS to pull images from ECR and reach AWS APIs.
resource "aws_vpc_security_group_egress_rule" "app_https" {
  security_group_id = aws_security_group.app.id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
  description       = "HTTPS out (ECR, S3, CodeDeploy, SSM)"
}

resource "aws_vpc_security_group_egress_rule" "app_http" {
  security_group_id = aws_security_group.app.id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
  description       = "HTTP out (OS package mirrors)"
}

resource "aws_vpc_security_group_egress_rule" "app_dns" {
  security_group_id = aws_security_group.app.id
  ip_protocol       = "udp"
  from_port         = 53
  to_port           = 53
  cidr_ipv4         = local.vpc_cidr
  description       = "DNS to the VPC resolver"
}

resource "aws_vpc_security_group_egress_rule" "app_to_onprem" {
  security_group_id = aws_security_group.app.id
  ip_protocol       = "-1"
  cidr_ipv4         = local.onprem_cidr
  description       = "To on-prem over the VPN (on-prem firewall filters)"
}
