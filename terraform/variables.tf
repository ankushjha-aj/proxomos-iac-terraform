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

# ---------- Proxmox host type ----------
variable "vm_arch" {
  description = "CPU architecture of the Proxmox host and its VMs: amd64 (x86 PC / VirtualBox lab) or arm64 (Proxmox VE for arm64, e.g. in UTM on an Apple Silicon Mac)"
  type        = string
  default     = "amd64"

  validation {
    condition     = contains(["amd64", "arm64"], var.vm_arch)
    error_message = "vm_arch must be \"amd64\" or \"arm64\"."
  }
}

variable "kvm" {
  description = "Hardware virtualisation inside Proxmox. Set false when the Proxmox host has no /dev/kvm (e.g. Proxmox in UTM on an M1/M2 Mac): VMs then run in software emulation, which is slow."
  type        = bool
  default     = true
}

# ---------- Ubuntu cloud image / template ----------
# Leave both null to use the pinned image for var.vm_arch (see locals.tf).
variable "ubuntu_image_url" {
  description = "Override: Ubuntu cloud image URL"
  type        = string
  default     = null
}

variable "ubuntu_image_sha256" {
  description = "Override: official SHA256 of ubuntu_image_url"
  type        = string
  default     = null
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

variable "ssh_jump" {
  description = "SSH jump host for reaching the servers, used in the ssh command shown by outputs and the dashboard. Empty = connect directly (e.g. UTM shared network)."
  type        = string
  default     = "root@127.0.0.1:2222" # VirtualBox NAT lab
}

variable "ssh_public_key_path" {
  description = "Public key injected into every VM via cloud-init"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}