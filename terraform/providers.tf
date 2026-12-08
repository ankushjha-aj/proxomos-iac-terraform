provider "proxmox" {
  endpoint  = var.pve_endpoint
  api_token = var.pve_api_token

  # Proxmox ships with a self-signed certificate.
  insecure = true
}
