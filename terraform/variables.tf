# ---------- Proxmox connection ----------
variable "pve_endpoint" {
  description = "Proxmox API URL"
  type        = string
  default     = "https://localhost:8006/"
}

variable "pve_api_token" {
  description = "API token in the form user@realm!tokenid=secret"
  type        = string
  sensitive   = true
}

variable "pve_node" {
  description = "Proxmox node name"
  type        = string
  default     = "pve"
}

variable "vm_datastore" {
  description = "Datastore for VM disks"
  type        = string
  default     = "local-lvm"
}

variable "image_datastore" {
  description = "Datastore that holds downloaded cloud images (needs 'import' content)"
  type        = string
  default     = "local"
}

variable "bridge" {
  description = "Network bridge for VMs"
  type        = string
  default     = "vmbr0"
}

# ---------- Ubuntu cloud image / template ----------
variable "ubuntu_image_url" {
  description = "Ubuntu 24.04 minimal cloud image (pinned release)"
  type        = string
  default     = "https://cloud-images.ubuntu.com/minimal/releases/noble/release-20261203/ubuntu-24.04-minimal-cloudimg-amd64.img"
}

variable "ubuntu_image_sha256" {
  description = "Official SHA256 of the image above"
  type        = string
  default     = "104057a8e744fa36b713544e6b8e73dc7af2ecbfd4fc24914b518b708906041d"
}

variable "template_vm_id" {
  type    = number
  default = 9000
}

# ---------- Servers (defined in ../config.yml) ----------
variable "vm_passwords" {
  description = "Console password per server name, e.g. { \"ankush-proxomos\" = \"...\" }. Set in terraform.tfvars."
  type        = map(string)
  default     = {}
  sensitive   = true
}

variable "dns_servers" {
  type    = list(string)
  default = ["10.0.2.3", "8.8.8.8"]
}

variable "ssh_public_key_path" {
  description = "Public key injected into every VM via cloud-init"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}