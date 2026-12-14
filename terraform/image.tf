# Proxmox downloads the Ubuntu minimal cloud image itself and verifies its checksum.
resource "proxmox_download_file" "ubuntu_noble_minimal" {
  node_name    = var.pve_node
  datastore_id = var.image_datastore
  content_type = "import"
  url          = local.image_url
  file_name    = "ubuntu-24.04-minimal-cloudimg-${var.vm_arch}.qcow2"

  checksum           = local.image_sha256
  checksum_algorithm = "sha256"
  upload_timeout     = 1800
  overwrite          = false
}
