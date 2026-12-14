# Reusable Ubuntu 24.04 template built from the cloud image.
resource "proxmox_virtual_environment_vm" "ubuntu_template" {
  name        = "ubuntu-2404-minimal-tpl"
  description = "Ubuntu 24.04 minimal cloud-init template. Managed by Terraform."
  tags        = ["terraform", "template", "ubuntu"]
  node_name   = var.pve_node
  vm_id       = var.template_vm_id

  template = true
  started  = false

  machine       = local.machine
  bios          = local.bios
  scsi_hardware = "virtio-scsi-single"

  cpu {
    cores = 1
    type  = local.cpu_type
  }

  memory {
    dedicated = 1024
  }

  agent {
    enabled = false
  }

  # UEFI variables disk, needed for OVMF/AAVMF (arm64).
  dynamic "efi_disk" {
    for_each = local.arm64 ? [1] : []
    content {
      datastore_id      = var.vm_datastore
      type              = "4m"
      pre_enrolled_keys = false
    }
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

# The bpg provider has no "kvm" setting, so on a Proxmox host without /dev/kvm
# (e.g. Proxmox in UTM on an M1/M2 Mac) turn KVM off on the template through the API.
# Clones inherit it. Needs only VM.Config.HWType, which the TerraformProv role has.
resource "terraform_data" "template_no_kvm" {
  count            = var.kvm ? 0 : 1
  triggers_replace = [proxmox_virtual_environment_vm.ubuntu_template.id]

  provisioner "local-exec" {
    command = "curl -fsSk -X PUT -H \"Authorization: PVEAPIToken=$PVE_TOKEN\" --data-urlencode kvm=0 \"$PVE_URL/api2/json/nodes/$PVE_NODE/qemu/$VM_ID/config\" >/dev/null"
    environment = {
      PVE_TOKEN = var.pve_api_token
      PVE_URL   = trimsuffix(var.pve_endpoint, "/")
      PVE_NODE  = var.pve_node
      VM_ID     = proxmox_virtual_environment_vm.ubuntu_template.vm_id
    }
  }
}
