# Reusable Ubuntu 24.04 template built from the cloud image.
resource "proxmox_virtual_environment_vm" "ubuntu_template" {
  name        = "ubuntu-2404-minimal-tpl"
  description = "Ubuntu 24.04 minimal cloud-init template. Managed by Terraform."
  tags        = ["terraform", "template", "ubuntu"]
  node_name   = var.pve_node
  vm_id       = var.template_vm_id

  template = true
  started  = false

  machine       = "q35"
  scsi_hardware = "virtio-scsi-single"

  cpu {
    cores = 1
    type  = "host"
  }

  memory {
    dedicated = 1024
  }

  agent {
    enabled = false
  }

  disk {
    datastore_id = var.vm_datastore
    import_from  = proxmox_download_file.ubuntu_noble_minimal.id
    interface    = "scsi0"
    size         = 8
    discard      = "on"
    iothread     = true
  }

  initialization {
    datastore_id = var.vm_datastore
    interface    = "scsi1" # minimal image's linux-kvm kernel can't read an IDE cloud-init CD
  }

  network_device {
    bridge = var.bridge
  }

  operating_system {
    type = "l26"
  }

  # Ubuntu cloud images log to the serial console.
  serial_device {}

  vga {
    type = "serial0"
  }
}
