# VMware vSphere / ESXi stack. Secret: export TF_VAR_vsphere_password=...
terraform {
  required_version = ">= 1.6.0"
  required_providers {
    vsphere = {
      source  = "hashicorp/vsphere"
      version = "~> 2.12"
    }
  }
}

variable "vsphere_password" {
  type      = string
  sensitive = true
}

provider "vsphere" {
  vsphere_server       = local.host.server
  user                 = local.host.user
  password             = var.vsphere_password
  allow_unverified_ssl = try(local.host.insecure_tls, false)
}

data "vsphere_datacenter" "dc" {
  name = local.host.datacenter
}

data "vsphere_compute_cluster" "cluster" {
  count         = try(local.host.cluster, "") != "" ? 1 : 0
  name          = local.host.cluster
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_host" "esxi" {
  count         = try(local.host.cluster, "") == "" ? 1 : 0
  name          = local.host.esxi_host
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_datastore" "ds" {
  name          = local.host.datastore
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_network" "net" {
  name          = local.host.network
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_virtual_machine" "template" {
  name          = local.host.template
  datacenter_id = data.vsphere_datacenter.dc.id
}

locals {
  resource_pool_id = try(local.host.cluster, "") != "" ? data.vsphere_compute_cluster.cluster[0].resource_pool_id : data.vsphere_host.esxi[0].resource_pool_id
}

resource "vsphere_virtual_machine" "vm" {
  for_each         = local.vms
  name             = each.key
  resource_pool_id = local.resource_pool_id
  datastore_id     = data.vsphere_datastore.ds.id
  num_cpus         = each.value.cpu
  memory           = each.value.memory_mb
  guest_id         = data.vsphere_virtual_machine.template.guest_id
  firmware         = data.vsphere_virtual_machine.template.firmware

  network_interface {
    network_id   = data.vsphere_network.net.id
    adapter_type = data.vsphere_virtual_machine.template.network_interface_types[0]
  }

  disk {
    label            = "disk0"
    size             = max(each.value.disk_gb, data.vsphere_virtual_machine.template.disks[0].size)
    thin_provisioned = true
  }

  clone {
    template_uuid = data.vsphere_virtual_machine.template.id
  }

  # cloud-init through VMware guestinfo (Ubuntu cloud images support this)
  extra_config = {
    "guestinfo.metadata" = base64encode(yamlencode({
      "local-hostname"   = each.key
      "instance-id"      = each.key
      "network"          = base64encode(each.value.network_config)
      "network.encoding" = "base64"
    }))
    "guestinfo.metadata.encoding" = "base64"
    "guestinfo.userdata"          = base64encode(each.value.user_data)
    "guestinfo.userdata.encoding" = "base64"
  }

  wait_for_guest_net_timeout = 5

  lifecycle {
    ignore_changes = [clone[0].template_uuid]
  }
}
