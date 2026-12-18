output "alb_url" {
  description = "Open this in a browser after the first deployment."
  value       = "http://${aws_lb.app.dns_name}"
}

output "ecr_repository_url" {
  value = aws_ecr_repository.app.repository_url
}

output "ecr_registry" {
  value = local.ecr_registry
}

output "artifacts_bucket" {
  description = "CodeDeploy revisions are uploaded here by the pipeline."
  value       = aws_s3_bucket.artifacts.bucket
}

output "codedeploy_app" {
  value = aws_codedeploy_app.app.name
}

output "codedeploy_group" {
  value = aws_codedeploy_deployment_group.app.deployment_group_name
}

output "cicd_user" {
  value = aws_iam_user.cicd.name
}

output "vpn_tunnel1_address" {
  value = var.enable_vpn ? aws_vpn_connection.onprem[0].tunnel1_address : null
}

output "vpn_tunnel2_address" {
  value = var.enable_vpn ? aws_vpn_connection.onprem[0].tunnel2_address : null
}

output "vpn_tunnel1_psk" {
  value     = var.enable_vpn ? aws_vpn_connection.onprem[0].tunnel1_preshared_key : null
  sensitive = true
}

output "vpn_tunnel2_psk" {
  value     = var.enable_vpn ? aws_vpn_connection.onprem[0].tunnel2_preshared_key : null
  sensitive = true
}

output "app_security_group_rules" {
  description = "Rules applied from security/rules.yaml (for checking)."
  value = {
    alb = keys(local.public_rules)
    app = keys(local.aws_private_rules)
  }
}
