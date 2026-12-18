# --- Shared by every stack (same file in vmware/proxmox/hyperv/kvm) ---
# Reads hypervisors.yaml, picks this host (var.host_name) and its VMs.

variable "host_name" {
  description = "Which host from hypervisors.yaml this run manages (scripts/onprem.sh sets it)."
  type        = string
}

variable "hypervisors_file" {
  type    = string
  default = "../../hypervisors.yaml"
}

locals {
  cfg  = yamldecode(file(var.hypervisors_file))
  host = one([for h in local.cfg.hosts : h if h.name == var.host_name])
  d    = local.cfg.defaults
  net  = local.cfg.network

  ssh_key = trimspace(file(pathexpand(local.d.ssh_public_key_file)))

  vms = {
    for v in local.cfg.vms : v.name => {
      name      = v.name
      role      = v.role
      ip        = v.ip
      cpu       = try(v.cpu, local.d.cpu)
      memory_mb = try(v.memory_mb, local.d.memory_mb)
      disk_gb   = try(v.disk_gb, local.d.disk_gb)
      user_data = templatefile("${path.module}/../../templates/user-data.yaml.tftpl", {
        hostname   = v.name
        domain     = local.net.domain
        admin_user = local.d.admin_user
        ssh_key    = local.ssh_key
      })
      network_config = templatefile("${path.module}/../../templates/network-config.yaml.tftpl", {
        ip      = v.ip
        prefix  = local.net.vm_subnet_prefix
        gateway = local.net.gateway
        dns     = local.net.dns
      })
    } if v.host == var.host_name
  }
}

output "vms" {
  description = "VMs created on this host."
  value       = { for k, v in local.vms : k => { ip = v.ip, role = v.role } }
}
