# Proxmox VE stack. Secret: export TF_VAR_proxmox_api_token='terraform@pve!tf=xxxxxxxx-....'
terraform {
  required_version = ">= 1.6.0"
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.89"
    }
  }
}

variable "proxmox_api_token" {
  type      = string
  sensitive = true
}

provider "proxmox" {
  endpoint  = local.host.endpoint
  api_token = var.proxmox_api_token
  insecure  = try(local.host.insecure_tls, false)
}

resource "proxmox_virtual_environment_vm" "vm" {
  for_each  = local.vms
  name      = each.key
  node_name = local.host.node
  tags      = ["hybrid", each.value.role]
  on_boot   = true

  clone {
    vm_id = local.host.template_id
    full  = true
  }

  agent {
    enabled = true
  }

  cpu {
    cores = each.value.cpu
    type  = "host"
  }

  memory {
    dedicated = each.value.memory_mb
  }

  disk {
    datastore_id = local.host.datastore
    interface    = "scsi0"
    size         = each.value.disk_gb
    discard      = "on"
  }

  network_device {
    bridge = local.host.bridge
  }

  operating_system {
    type = "l26"
  }

  initialization {
    datastore_id = local.host.datastore

    ip_config {
      ipv4 {
        address = "${each.value.ip}/${local.net.vm_subnet_prefix}"
        gateway = local.net.gateway
      }
    }

    dns {
      domain  = local.net.domain
      servers = local.net.dns
    }

    user_account {
      username = local.d.admin_user
      keys     = [local.ssh_key]
    }
  }
}
