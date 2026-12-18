# Microsoft Hyper-V stack (WinRM over HTTPS). Secret: export TF_VAR_hyperv_password=...
# Prepare the host once: README section 4.3 (enable WinRM HTTPS, make the template VHDX).
terraform {
  required_version = ">= 1.6.0"
  required_providers {
    hyperv = {
      source  = "taliesins/hyperv"
      version = "~> 1.2"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }
}

variable "hyperv_password" {
  type      = string
  sensitive = true
}

provider "hyperv" {
  user     = local.host.user
  password = var.hyperv_password
  host     = local.host.server
  port     = 5986
  https    = true
  insecure = try(local.host.insecure_tls, false)
  use_ntlm = true
  timeout  = "60s"
}

# cloud-init "NoCloud" seed (volume label CIDATA) for each VM
data "archive_file" "seed" {
  for_each    = local.vms
  type        = "zip"
  output_path = "${path.module}/.seed/${each.key}.zip"

  source {
    filename = "user-data"
    content  = each.value.user_data
  }
  source {
    filename = "meta-data"
    content  = "instance-id: ${each.key}\nlocal-hostname: ${each.key}\n"
  }
  source {
    filename = "network-config"
    content  = each.value.network_config
  }
}

resource "hyperv_iso_image" "seed" {
  for_each                  = local.vms
  volume_name               = "CIDATA"
  source_zip_file_path      = data.archive_file.seed[each.key].output_path
  source_zip_file_path_hash = data.archive_file.seed[each.key].output_sha
  destination_iso_file_path = "${local.host.vm_path}\\${each.key}\\seed.iso"
  iso_media_type            = "cdr"
  iso_file_system_type      = "iso9660|joliet"
}

resource "hyperv_vhd" "disk" {
  for_each = local.vms
  path     = "${local.host.vm_path}\\${each.key}\\${each.key}.vhdx"
  source   = local.host.template_vhdx
  size     = each.value.disk_gb * 1024 * 1024 * 1024
}

resource "hyperv_machine_instance" "vm" {
  for_each               = local.vms
  name                   = each.key
  generation             = 2
  processor_count        = each.value.cpu
  static_memory          = true
  memory_startup_bytes   = each.value.memory_mb * 1024 * 1024
  state                  = "Running"
  automatic_start_action = "Start"
  automatic_stop_action  = "ShutDown"

  vm_firmware {
    enable_secure_boot   = "On"
    secure_boot_template = "MicrosoftUEFICertificateAuthority"
  }

  network_adaptors {
    name        = "eth0"
    switch_name = local.host.switch
  }

  hard_disk_drives {
    controller_type     = "Scsi"
    controller_number   = 0
    controller_location = 0
    path                = hyperv_vhd.disk[each.key].path
  }

  dvd_drives {
    controller_number   = 0
    controller_location = 1
    path                = hyperv_iso_image.seed[each.key].destination_iso_file_path
  }
}
