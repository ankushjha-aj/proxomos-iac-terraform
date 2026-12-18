# Architecture-specific settings, picked by var.vm_arch and var.kvm.
locals {
  # Ubuntu 24.04 minimal cloud images, pinned release, with their official SHA256
  # (https://cloud-images.ubuntu.com/minimal/releases/noble/release-20261203/SHA256SUMS).
  ubuntu_images = {
    amd64 = {
      url    = "https://cloud-images.ubuntu.com/minimal/releases/noble/release-20261203/ubuntu-24.04-minimal-cloudimg-amd64.img"
      sha256 = "104057a8e744fa36b713544e6b8e73dc7af2ecbfd4fc24914b518b708906041d"
    }
    arm64 = {
      url    = "https://cloud-images.ubuntu.com/minimal/releases/noble/release-20261203/ubuntu-24.04-minimal-cloudimg-arm64.img"
      sha256 = "2918d259f1cf0139b452a6c77d780bda5bffd32368f9065931273947737910f7"
    }
  }
  image_url    = coalesce(var.ubuntu_image_url, local.ubuntu_images[var.vm_arch].url)
  image_sha256 = coalesce(var.ubuntu_image_sha256, local.ubuntu_images[var.vm_arch].sha256)

  arm64 = var.vm_arch == "arm64"

  # arm64 VMs use the "virt" machine and UEFI (AAVMF); x86 keeps q35 + SeaBIOS.
  machine = local.arm64 ? "virt" : "q35"
  bios    = local.arm64 ? "ovmf" : "seabios"

  # "host" needs KVM. Without it, emulate the most capable CPU QEMU offers.
  cpu_type = var.kvm ? "host" : (local.arm64 ? "max" : "x86-64-v2-AES")

  ssh_prefix = var.ssh_jump == "" ? "ssh" : "ssh -J ${var.ssh_jump}"
}
