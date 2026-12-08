# Proxmox downloads the Ubuntu minimal cloud image itself and verifies its checksum.
resource "proxmox_download_file" "ubuntu_noble_minimal" {
  node_name    = var.pve_node
  datastore_id = var.image_datastore
  content_type = "import"
  url          = var.ubuntu_image_url
  file_name    = "ubuntu-24.04-minimal-cloudimg-amd64.qcow2"

  checksum           = var.ubuntu_image_sha256
  checksum_algorithm = "sha256"
  upload_timeout     = 1800
  overwrite          = false
}
