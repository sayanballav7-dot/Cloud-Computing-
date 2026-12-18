# KVM / libvirt stack (connects over SSH: uri qemu+ssh://user@host/system).
# The SSH user must be in the 'libvirt' group on the KVM host. No password needed.
terraform {
  required_version = ">= 1.6.0"
  required_providers {
    libvirt = {
      source  = "dmacvicar/libvirt"
      version = "0.8.3" # 0.9.x changed the whole schema; keep 0.8.3 for this code
    }
  }
}

provider "libvirt" {
  uri = local.host.uri
}

resource "libvirt_volume" "base" {
  name   = "ubuntu-2404-base.qcow2"
  pool   = local.host.pool
  source = local.host.base_image_url
  format = "qcow2"
}

resource "libvirt_volume" "disk" {
  for_each       = local.vms
  name           = "${each.key}.qcow2"
  pool           = local.host.pool
  base_volume_id = libvirt_volume.base.id
  size           = each.value.disk_gb * 1024 * 1024 * 1024
  format         = "qcow2"
}

resource "libvirt_cloudinit_disk" "seed" {
  for_each       = local.vms
  name           = "${each.key}-seed.iso"
  pool           = local.host.pool
  user_data      = each.value.user_data
  network_config = each.value.network_config
  meta_data      = "instance-id: ${each.key}\nlocal-hostname: ${each.key}\n"
}

resource "libvirt_domain" "vm" {
  for_each   = local.vms
  name       = each.key
  vcpu       = each.value.cpu
  memory     = each.value.memory_mb
  autostart  = true
  qemu_agent = true
  cloudinit  = libvirt_cloudinit_disk.seed[each.key].id

  cpu {
    mode = "host-passthrough"
  }

  disk {
    volume_id = libvirt_volume.disk[each.key].id
  }

  network_interface {
    bridge = local.host.bridge
  }

  console {
    type        = "pty"
    target_type = "serial"
    target_port = "0"
  }
}
