# Servers are defined in ../config.yml: one VM per entry under "servers:".
locals {
  config = yamldecode(file("${path.module}/../config.yml"))

  # Each server = defaults overridden by its own fields, keyed by name.
  servers = { for s in local.config.servers : s.name => merge(local.config.defaults, s) }
}

# Fallback console password for servers that have none in var.vm_passwords.
resource "random_password" "vm" {
  for_each = local.servers
  length   = 16
  special  = false
}

# Ubuntu servers, linked-cloned from the template and configured by cloud-init.
# Proxmox passes the VM name to cloud-init as the hostname, so hostname = VM name.
resource "proxmox_virtual_environment_vm" "server" {
  for_each = local.servers

  name        = each.value.name
  description = "Managed by Terraform (config.yml)."
  tags        = each.value.tags
  node_name   = var.pve_node
  vm_id       = each.value.vm_id

  clone {
    vm_id = proxmox_virtual_environment_vm.ubuntu_template.vm_id
    full  = false
  }

  started = true
  on_boot = true

  cpu {
    cores = each.value.cpu
    type  = "host"
  }

  memory {
    dedicated = each.value.memory_mb
  }

  agent {
    enabled = false
  }

  disk {
    datastore_id = var.vm_datastore
    interface    = "scsi0"
    size         = each.value.disk_gb
  }

  network_device {
    bridge = var.bridge
  }

  initialization {
    datastore_id = var.vm_datastore
    interface    = "scsi1" # minimal image's linux-kvm kernel can't read an IDE cloud-init CD

    ip_config {
      ipv4 {
        address = each.value.ip
        gateway = each.value.gateway
      }
    }

    dns {
      servers = var.dns_servers
    }

    user_account {
      username = each.value.username
      password = lookup(var.vm_passwords, each.key, random_password.vm[each.key].result)
      keys     = [trimspace(file(pathexpand(var.ssh_public_key_path)))]
    }
  }

  lifecycle {
    precondition {
      condition     = can(regex("^[a-z0-9]([a-z0-9-]*[a-z0-9])?$", each.value.name))
      error_message = "Server name '${each.value.name}' must be lowercase letters, digits and '-' (it is used as the hostname)."
    }
  }
}
