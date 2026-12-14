# Proxomos-IAC

Terraform provisioning of an Ubuntu server on a local Proxmox VE lab.

## Lab setup

| Layer | Details |
|---|---|
| Host | Windows 10 laptop, VirtualBox 7.2.22 |
| Hypervisor | Proxmox VE 9.3.1 in a VirtualBox VM (6 GB RAM, 2 vCPU, nested VT-x on) |
| Access | Web UI `https://localhost:8006`; SSH `ssh -p 2222 root@127.0.0.1` (VirtualBox NAT port forwards) |
| Terraform | 1.10.x with the `bpg/proxmox` provider 0.125 |
| State | Local only: `terraform/state/terraform.tfstate` |

## What Terraform creates

```
Ubuntu 24.04 minimal cloud image ──► Template (VMID 9000) ──► one VM per entry in config.yml
  downloaded by Proxmox,             q35, virtio-scsi,        linked clone, 1 vCPU, 1 GB RAM,
  SHA256-verified                     cloud-init on scsi1       (ankush-proxomos, VMID 101, 10.0.2.20)
```

| File | Purpose |
|---|---|
| `versions.tf` | Terraform and provider versions; local backend |
| `providers.tf` | Proxmox API endpoint and token |
| `variables.tf` | Every tunable value, with defaults |
| `locals.tf` | Per-architecture settings (amd64 / arm64): Ubuntu image, machine, BIOS, CPU type |
| `image.tf` | Proxmox downloads and checksums the Ubuntu cloud image |
| `template.tf` | Reusable Ubuntu template built from the image |
| `../config.yml` | **The server list**: name (= hostname), VMID, IP, username, CPU, RAM, disk |
| `server.tf` | Builds one VM per `config.yml` entry, cloned from the template and configured by cloud-init |
| `outputs.tf` | Per-server summary and SSH command; console passwords (sensitive) |
| `terraform.tfvars` | API token and per-server passwords (`vm_passwords`). **Git-ignored**; see `terraform.tfvars.example` |

## Authentication

Terraform does not use root. It uses a dedicated API token:

- User `terraform@pve`
- Role `TerraformProv`: only the VM, datastore and SDN privileges Terraform needs
- Token `terraform@pve!tf`

## Demo

```powershell
cd terraform
terraform init
terraform apply          # image -> template -> server (about 3 min on first run, mostly the image download)
terraform output
terraform plan           # shows "No changes": the infrastructure matches the code

# Log in to the server through the Proxmox host (root password, then the SSH key)
ssh -J root@127.0.0.1:2222 ankush@10.0.2.20

# Or log in from the Proxmox web console (VM 101 > Console) as "ankush"; passwords:
terraform output -json vm_passwords

# Add a server: copy a block in config.yml, change name / vm_id / ip, then terraform apply
# Resize: change memory_mb or cpu in config.yml, then terraform apply (in-place update)
terraform destroy        # removes the server, template and image
```

## Dashboard (UI for config.yml + Terraform)

The dashboard is in the `dashboard/` folder of this repo.

- **Windows:** double-click `dashboard\start-dashboard.bat`.
- **Mac:** double-click `dashboard/start-dashboard.command` (see "Setup on a Mac" below).

It opens **http://localhost:8790**. Keep its window open while you use the page.

- **Servers table**: everything in `config.yml`, with live Proxmox status (running / stopped / not deployed). Click a row for **server details**: live uptime, CPU, memory and network, all settings, the SSH command, and **Show password** (the one you set, or Terraform's random one; hidden again after 30 s).
- **+ Add server / Edit / Delete**: a form for name (= hostname), VM ID, IP, user, CPU, RAM, disk and password. Values are checked before saving: unique name, VMID and IP, no reserved IPs, no disk shrink, and limits that fit the host. Saving writes `config.yml`; the password goes into `terraform.tfvars` (blank = keep current, or random for a new server). **Save & Plan** and **Apply** also work right inside the form.
- **Init / Validate / Plan / Apply / Output**: run Terraform with live, colour-coded output. **Apply** is enabled only after a successful Plan with changes, and only while the config is unchanged since that Plan, so you always apply exactly what you reviewed. It asks for confirmation and warns when the plan destroys anything.
- Local only: bound to `localhost`; every change needs a session token from the page.
- Runs on Windows PowerShell 5.1 (built in) or PowerShell 7 on Mac/Linux: no Python or Node needed.

## Setup on a Mac

1. Install the tools (with [Homebrew](https://brew.sh)):
   ```bash
   brew install git hashicorp/tap/terraform
   brew install powershell        # a formula now, no longer a cask
   ```
2. Get the code:
   ```bash
   git clone https://github.com/ankushjha-aj/proxomos-iac-terraform.git ~/Proxomos-IAC
   cd ~/Proxomos-IAC
   ```
3. Create the secrets file (it is never in git): `cp terraform/terraform.tfvars.example terraform/terraform.tfvars`, then fill in
   `pve_endpoint` (the Proxmox address, e.g. `https://192.168.1.50:8006/`), `pve_api_token` and `vm_passwords`.
   Copy the old `terraform.tfvars` from the Windows laptop instead if you have it.
4. Terraform state: to keep managing the **same** VMs, copy `terraform/state/terraform.tfstate` from the Windows laptop
   to the same place on the Mac. Without it, Terraform does not know the existing VMs and would try to create them again.
5. SSH key: Terraform puts `~/.ssh/id_ed25519.pub` into every VM. Create one if you have none: `ssh-keygen -t ed25519`.
6. Run:
   ```bash
   cd terraform && terraform init && terraform plan     # should say "No changes" if state was copied
   cd ../dashboard && chmod +x start-dashboard.command && ./start-dashboard.command
   ```

The Mac must be able to reach Proxmox over the network: either an x86 Proxmox on another machine, or Proxmox for arm64
in UTM on the Mac itself (next section).

## Proxmox on an Apple Silicon Mac (UTM)

The x86 Proxmox ISO does not boot on an Apple Silicon Mac, and VirtualBox there runs only ARM guests. Use the official
**Proxmox VE for arm64** ISO in [UTM](https://mac.getutm.app) instead. M1/M2 chips have no nested virtualisation, so
Proxmox gets no `/dev/kvm` and its VMs run in software emulation: slower, but fine for a lab (an Ubuntu VM boots in
about 90 s). Tested on a MacBook Air M2, 16 GB, macOS 26.

| Layer | Details |
|---|---|
| UTM VM `Proxmox-ARM64` | QEMU backend, aarch64 `virt`, 4 vCPU, 6 GB RAM, 64 GB VirtIO disk, **Shared** network |
| Proxmox VE 9.3 (arm64) | `https://192.168.64.10:8006`, node `pve`, `ssh root@192.168.64.10` |
| Servers | On UTM's shared network `192.168.64.0/24`, gateway/DNS `192.168.64.1`: `ssh ankush@192.168.64.20`, no jump host |

1. `brew install --cask utm`, then download `proxmox-ve_9.3-1-arm64.iso` from https://www.proxmox.com/en/downloads
   and check its SHA256 against the published one (`a09facb3…0a8de`). If the official server is slow, use a mirror
   (e.g. `mirrors.tuna.tsinghua.edu.cn/proxmox/iso/`); the checksum proves the file is identical.
2. Create the UTM VM above (Virtualize > Linux, or UTM's AppleScript), attach the ISO and **add a display** if you want
   to use the graphical installer. Install with filesystem **ext4** on the VirtIO disk, hostname `pve.<domain>`,
   IP `192.168.64.10/24`, gateway and DNS `192.168.64.1`. Then remove the ISO from the VM.
3. On Proxmox (as root): allow cloud-image imports, then create the Terraform user, role and token:
   ```bash
   pvesm set local --content iso,vztmpl,backup,import
   pveum role add TerraformProv -privs "Datastore.Allocate Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit Pool.Allocate SDN.Use Sys.Audit Sys.Console Sys.Modify VM.Allocate VM.Audit VM.Clone VM.Config.CDROM VM.Config.Cloudinit VM.Config.CPU VM.Config.Disk VM.Config.HWType VM.Config.Memory VM.Config.Network VM.Config.Options VM.Migrate VM.PowerMgmt VM.GuestAgent.Audit"
   pveum user add terraform@pve
   pveum aclmod / -user terraform@pve -role TerraformProv
   pveum user token add terraform@pve tf --privsep 0     # put "terraform@pve!tf=<secret>" in pve_api_token
   ```
4. In `terraform/terraform.tfvars` set `pve_endpoint = "https://192.168.64.10:8006/"` and the arm64 block shown in
   `terraform.tfvars.example` (`vm_arch = "arm64"`, `kvm = false`, `ssh_jump = ""`, `dns_servers`). In `config.yml`
   use gateway `192.168.64.1` and server IPs from `192.168.64.20` up.
5. `terraform init && terraform apply`, as in the demo above.

What `vm_arch = "arm64"` and `kvm = false` change (see `terraform/locals.tf`): the arm64 Ubuntu image, machine `virt`
with UEFI (`ovmf` + an EFI disk), CPU type `max` instead of `host`, and `terraform_data.template_no_kvm`, which sets
`kvm: 0` on the template through the API (the provider has no such setting) so every clone starts without KVM.

Proxmox runs only while UTM runs the VM: start it with `utmctl start Proxmox-ARM64` before using Terraform or the dashboard.

## Notes

- The minimal Ubuntu image uses a cut-down kernel that cannot read an IDE CD-ROM. The cloud-init drive is therefore attached as `scsi1`; with Proxmox's default (`ide2`) the VM boots without network or hostname.
- Use `127.0.0.1`, not `localhost`, for SSH: the VirtualBox port forward listens on IPv4 only.
- `enable-vtx-for-virtualbox.bat` and `restore-windows-hypervisor.bat` switch the Windows hypervisor off and on again, so VirtualBox can offer nested VT-x.
