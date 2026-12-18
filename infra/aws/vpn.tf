# Site-to-Site VPN: the hybrid link between AWS (10.20.0.0/16) and on-prem (10.10.0.0/16).
# Off by default (costs ~USD 0.05/hour). Turn on with enable_vpn = true in Week 3-4.
# On-prem side: ansible role 'strongswan' reads the outputs below.

resource "aws_vpn_gateway" "vgw" {
  count  = var.enable_vpn ? 1 : 0
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${local.name}-vgw" }
}

resource "aws_customer_gateway" "onprem" {
  count      = var.enable_vpn ? 1 : 0
  bgp_asn    = var.onprem_bgp_asn
  ip_address = var.onprem_public_ip
  type       = "ipsec.1"
  tags       = { Name = "${local.name}-onprem-cgw" }
}

resource "aws_vpn_connection" "onprem" {
  count               = var.enable_vpn ? 1 : 0
  vpn_gateway_id      = aws_vpn_gateway.vgw[0].id
  customer_gateway_id = aws_customer_gateway.onprem[0].id
  type                = "ipsec.1"
  static_routes_only  = true
  tags                = { Name = "${local.name}-s2s-vpn" }
}

resource "aws_vpn_connection_route" "onprem" {
  count                  = var.enable_vpn ? 1 : 0
  vpn_connection_id      = aws_vpn_connection.onprem[0].id
  destination_cidr_block = local.onprem_cidr
}

# Send on-prem traffic from both route tables into the VPN gateway.
resource "aws_vpn_gateway_route_propagation" "public" {
  count          = var.enable_vpn ? 1 : 0
  vpn_gateway_id = aws_vpn_gateway.vgw[0].id
  route_table_id = aws_route_table.public.id
}

resource "aws_vpn_gateway_route_propagation" "private" {
  count          = var.enable_vpn ? 1 : 0
  vpn_gateway_id = aws_vpn_gateway.vgw[0].id
  route_table_id = aws_route_table.private.id
}
