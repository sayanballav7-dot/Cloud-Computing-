variable "project" {
  description = "Name prefix for every resource."
  type        = string
  default     = "hybrid"
}

variable "env" {
  description = "dev, staging or prod."
  type        = string
  default     = "dev"
}

variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "rules_file" {
  description = "Path to the single security rules file."
  type        = string
  default     = "../../security/rules.yaml"
}

variable "instance_type" {
  description = "t3.micro keeps you inside the free tier / USD 10 budget."
  type        = string
  default     = "t3.micro"
}

variable "asg_min" {
  type    = number
  default = 1
}

variable "asg_desired" {
  type    = number
  default = 2
}

variable "asg_max" {
  type    = number
  default = 3
}

variable "enable_nat_gateway" {
  description = "NAT gateway costs about USD 1.1/day. Off by default: app instances sit in public subnets with no inbound access except from the ALB."
  type        = bool
  default     = false
}

variable "enable_vpn" {
  description = "Site-to-Site VPN costs about USD 1.2/day. Turn on in Week 3-4 when the on-prem side is ready."
  type        = bool
  default     = false
}

variable "onprem_public_ip" {
  description = "Public IP of your on-prem VPN device (router / strongSwan VM). Needed only when enable_vpn = true."
  type        = string
  default     = "203.0.113.10"
}

variable "onprem_bgp_asn" {
  type    = number
  default = 65000
}

variable "alert_email" {
  description = "Email for budget and CloudWatch alarms."
  type        = string
}

variable "create_budget" {
  description = "Create the USD 10 monthly budget alert here too (skip if you made it by hand in Week 1)."
  type        = bool
  default     = false
}

variable "monthly_budget_usd" {
  type    = string
  default = "10"
}

variable "image_tag" {
  description = "Initial image tag for new instances. The pipeline deploys real tags through CodeDeploy."
  type        = string
  default     = "latest"
}
