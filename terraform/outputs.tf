output "template" {
  value = "${proxmox_virtual_environment_vm.ubuntu_template.name} (VMID ${proxmox_virtual_environment_vm.ubuntu_template.vm_id})"
}

output "servers" {
  description = "Servers from config.yml"
  value = {
    for name, s in local.servers : name => {
      vm_id     = s.vm_id
      hostname  = name
      ip        = split("/", s.ip)[0]
      username  = s.username
      cpu       = s.cpu
      memory_mb = s.memory_mb
      disk_gb   = s.disk_gb
      ssh       = "ssh -J root@127.0.0.1:2222 ${s.username}@${split("/", s.ip)[0]}"
    }
  }
}

output "vm_passwords" {
  description = "Console password per server"
  sensitive   = true
  value = {
    for name, _ in local.servers : name => lookup(var.vm_passwords, name, random_password.vm[name].result)
  }
}
