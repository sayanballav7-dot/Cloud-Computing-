# Reads security/rules.yaml - the ONLY place network rules are defined.
locals {
  rules = yamldecode(file(var.rules_file))

  public_rules = {
    for r in local.rules.public : r.name => {
      from        = try(r.from_port, r.port)
      to          = try(r.to_port, r.port)
      protocol    = r.protocol
      cidr        = r.source
      description = try(r.description, r.name)
    }
  }

  aws_private_rules = {
    for r in local.rules.aws_private : r.name => {
      from        = try(r.from_port, r.port)
      to          = try(r.to_port, r.port)
      protocol    = r.protocol
      cidr        = r.source
      description = try(r.description, r.name)
    }
  }

  vpc_cidr    = local.rules.networks.aws_vpc
  onprem_cidr = local.rules.networks.onprem
  name        = "${var.project}-${var.env}"
}
