# Proxomos-IAC: Mac lab

Create, change and delete Ubuntu servers on a local **Proxmox VE** lab with **Terraform**, from one simple file (`config.yml`) or from a small web dashboard.

You describe the servers you want (name, VM ID, IP, user, CPU, RAM, disk). Terraform then builds them on Proxmox and keeps them in line with that description:

- **Add** a server: add an entry.
- **Resize** a server: change its numbers.
- **Delete** a server: remove its entry.

Run `terraform apply` after each change.

> **Branches.** This is the `mac` branch: Proxmox VE for arm64 in UTM on an Apple Silicon Mac.
> For Proxmox (x86) in VirtualBox on a Windows laptop, use the `windows` branch.
> Cut work branches from the branch of your lab and merge back into it. `main` stays empty.

![Dashboard](docs/dashboard-screens-new/01-overview-servers.png)

---

## Contents

1. [How it works](#how-it-works)
2. [The lab](#the-lab)
3. [Repository layout](#repository-layout)
4. [Prerequisites](#prerequisites)
5. [Setup, step by step](#setup-step-by-step)
6. [Daily use](#daily-use)
7. [Dashboard](#dashboard)
8. [Security and secrets](#security-and-secrets)
9. [Troubleshooting and notes](#troubleshooting-and-notes)

---

## How it works

```
 config.yml  ─┐
 (servers)    │                      Proxmox VE arm64 (API on :8006)
              ├──►  Terraform  ──►  ┌───────────────────────────────────────────────────────────┐
 terraform.   │    (bpg/proxmox)    │ 1. Image     Ubuntu 24.04 minimal cloud image (arm64),      │
 tfvars ──────┘                     │              downloaded by Proxmox, SHA256-checked          │
 (API token,                        │ 2. Template  VMID 9000, built once from the image,          │
  passwords)                        │              switched to software emulation (kvm: 0)       │
                                    │ 3. Servers   one linked clone per config.yml entry,          │
        ▲                           │              set up on first boot by cloud-init             │
        │                           │              (hostname, user, password, SSH key, IP, DNS)    │
   Dashboard (localhost:8790)       └───────────────────────────────────────────────────────────┘
   edits config.yml and passwords, runs Terraform
```

When you run `terraform apply`:

1. **Image.** Proxmox downloads the Ubuntu 24.04 *minimal* cloud image for arm64 (pinned release) and checks its SHA256. This happens only on the first run.
2. **Template.** Terraform builds a template VM (VMID 9000) from the image once:
   - machine `virt` with UEFI (`ovmf` plus an EFI disk);
   - CPU type `max`;
   - virtio-scsi, a cloud-init drive and the QEMU guest agent.

   A `terraform_data.template_no_kvm` step then sets `kvm: 0` on the template through the Proxmox API, so every clone starts in software emulation. The provider has no setting for this.
3. **Servers.** For every entry in `config.yml`, Terraform makes a **linked clone** of the template. It then sets the CPU, RAM, disk size and static IP. cloud-init configures the rest on first boot:
   - hostname = server name;
   - your user and password;
   - your SSH public key;
   - DNS.
4. **State.** Terraform records what it built in `terraform/state/terraform.tfstate`. Later runs change only what differs from `config.yml`:
   - a new entry is created;
   - a changed entry is updated in place;
   - a removed entry is destroyed.

### Why this setup on a Mac

- **Proxmox for arm64.** The x86 Proxmox ISO does not boot on Apple Silicon, and VirtualBox on Apple Silicon runs only ARM guests. The Mac therefore runs the official **Proxmox VE for arm64** in UTM.
- **Software emulation.** M1/M2 chips cannot pass virtualisation through to a VM, so Proxmox has no `/dev/kvm`. Its servers run in emulation: slower, but fine for a lab. An Ubuntu server boots in about 90 s.

---

## The lab

| Layer | Details |
|---|---|
| Host | MacBook Air M2, 16 GB RAM, macOS 26, UTM 5 |
| UTM VM `Proxmox-ARM64` | QEMU backend, aarch64 `virt`, 4 vCPU, 6 GB RAM, 64 GB VirtIO disk, **Shared** network |
| Proxmox | Proxmox VE 9.3 (arm64), node `pve`. Web UI `https://192.168.64.10:8006`, SSH `ssh root@192.168.64.10` |
| Server network | UTM's shared network `192.168.64.0/24`. The Mac is `192.168.64.1`, which is also the gateway and DNS. Servers from `192.168.64.20` up. |
| SSH to a server | Direct from the Mac: `ssh ankush@192.168.64.20`. No jump host is needed. |
| Terraform | 1.10 or later, `bpg/proxmox` provider 0.125, local state |

---

## Repository layout

| Path | Purpose |
|---|---|
| `config.yml` | **The server list.** Defaults, plus one entry per server: `name` (= hostname), `vm_id`, `ip`, `username`, `cpu`, `memory_mb`, `disk_gb` |
| `terraform/versions.tf` | Terraform and provider versions; local state in `terraform/state/` |
| `terraform/providers.tf` | Proxmox API endpoint and token |
| `terraform/variables.tf` | Every tunable value, with defaults (`vm_arch`, `kvm`, `ssh_jump`, DNS, datastores, SSH key, …) |
| `terraform/locals.tf` | Settings derived from `vm_arch` and `kvm`: Ubuntu image, machine type, BIOS, CPU type, SSH command |
| `terraform/image.tf` | Proxmox downloads and checks the Ubuntu cloud image |
| `terraform/template.tf` | The template VM (9000), plus the step that turns KVM off for it |
| `terraform/server.tf` | One VM per `config.yml` entry, cloned from the template and configured by cloud-init |
| `terraform/outputs.tf` | Per-server summary with the SSH command; passwords (sensitive) |
| `terraform/terraform.tfvars` | **Secrets and lab settings**: API token, Proxmox address, passwords, arm64 switches. Template: `terraform.tfvars.example` |
| `dashboard/` | Local web UI. See [dashboard/README.md](dashboard/README.md) |
| `docs/` | Full guide (PDF / Word) and dashboard screenshots |

---

## Prerequisites

Install the tools with [Homebrew](https://brew.sh):

```bash
brew install git hashicorp/tap/terraform
brew install powershell          # PowerShell 7 for the dashboard (a formula now, not a cask)
brew install --cask utm          # runs the Proxmox VM
```

Create an SSH key if you have none:

```bash
ssh-keygen -t ed25519
```

Terraform copies `~/.ssh/id_ed25519.pub` into every server, so the key must exist before the first apply.

**Proxmox ISO.** Download `proxmox-ve_9.3-1-arm64.iso` from https://www.proxmox.com/en/downloads and check its SHA256:

```bash
shasum -a 256 proxmox-ve_9.3-1-arm64.iso
# a09facb34d2fcc9f5d169a85b55b008784792ac4d6e25901397854251ed0a8de
```

If the official server is slow, use a mirror, for example `mirrors.tuna.tsinghua.edu.cn/proxmox/iso/`. The checksum proves the file is identical.

**Hardware.** An Apple Silicon Mac with 16 GB of RAM. Proxmox takes 6 GB while it runs, and about 64 GB of disk.

---

## Setup, step by step

### Step 1: Create the Proxmox VM in UTM

In UTM, choose **Create a New Virtual Machine > Virtualize > Linux**, then set:

- 4 vCPU, 6144 MB RAM;
- a 64 GB VirtIO disk;
- network mode **Shared**;
- name `Proxmox-ARM64`;
- the arm64 ISO as the boot image;
- a display, which you need for the graphical installer.

### Step 2: Install Proxmox

Start the VM and install Proxmox with these settings:

- filesystem **ext4** on the VirtIO disk;
- hostname `pve.<domain>`;
- IP `192.168.64.10/24`;
- gateway and DNS `192.168.64.1`.

When the install finishes, shut the VM down and remove the ISO from its drive in UTM. Otherwise it boots into the installer again. Then start it again.

Open `https://192.168.64.10:8006`. The certificate is self-signed, so the browser warns once.

Copy your Mac's SSH key to Proxmox, so you can log in without the root password:

```bash
ssh-copy-id root@192.168.64.10
```

### Step 3: Create the Terraform user and token on Proxmox

Terraform never uses root. Run on Proxmox (`ssh root@192.168.64.10`):

```bash
# Allow the "local" storage to hold imported cloud images
pvesm set local --content iso,vztmpl,backup,import

# A role with only the privileges Terraform needs
pveum role add TerraformProv -privs "Datastore.Allocate Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit Pool.Allocate SDN.Use Sys.Audit Sys.Console Sys.Modify VM.Allocate VM.Audit VM.Clone VM.Config.CDROM VM.Config.Cloudinit VM.Config.CPU VM.Config.Disk VM.Config.HWType VM.Config.Memory VM.Config.Network VM.Config.Options VM.Migrate VM.PowerMgmt VM.GuestAgent.Audit"

# The user, its permission, and an API token
pveum user add terraform@pve
pveum aclmod / -user terraform@pve -role TerraformProv
pveum user token add terraform@pve tf --privsep 0
```

The last command prints the token secret **once**. Copy it into `terraform.tfvars` in the next step.

`VM.Config.HWType` is required: it lets Terraform turn KVM off on the template.

### Step 4: Get the code and fill in `terraform.tfvars`

```bash
git clone -b mac https://github.com/ankushjha-aj/proxomos-iac-terraform.git
cd proxomos-iac-terraform
cp terraform/terraform.tfvars.example terraform/terraform.tfvars    # if you don't have one yet
```

```hcl
pve_endpoint  = "https://192.168.64.10:8006/"
pve_api_token = "terraform@pve!tf=<secret>"
pve_node      = "pve"

vm_arch     = "arm64"                      # arm64 Ubuntu image, UEFI, machine "virt"
kvm         = false                        # no nested KVM on M1/M2: software emulation
ssh_jump    = ""                           # servers are reachable directly, no jump host
dns_servers = ["192.168.64.1", "8.8.8.8"]

# Console password per server (name must match config.yml). Optional.
vm_passwords = {
  "ankush-web-1" = "<password>"
}
```

A server with no entry in `vm_passwords` gets a random password. Show it with `terraform output -json vm_passwords`.

### Step 5: Describe your servers in `config.yml`

```yaml
defaults:
  username: ankush
  cpu: 1
  memory_mb: 1024
  disk_gb: 10
  gateway: 192.168.64.1
  tags: [terraform, ubuntu]

servers:
  - name: ankush-web-1         # VM name and hostname: lowercase, digits, "-"
    vm_id: 101                 # unique
    ip: 192.168.64.20/24       # unique, same /24 as the gateway
    disk_gb: 20                # any field here overrides the default
```

Rules, which the dashboard also checks:

- name, VM ID and IP must be unique;
- these IPs are reserved and refused: `.0`, the gateway (`.1`), Proxmox (`.10`) and `.255`;
- the IP must be in the gateway's `/24` network;
- disks can grow but never shrink.

### Step 6: Build everything with Terraform

```bash
cd terraform
terraform init        # first time only: downloads the Proxmox provider
terraform plan        # shows what will be created / changed / destroyed
terraform apply       # type "yes": image -> template -> servers
terraform output      # per-server summary with the SSH command
```

The first apply takes a few minutes: the image download, then about 90 s for each server to boot in emulation. Running `terraform plan` afterwards should print **"No changes"**, which means the servers match the code.

### Step 7: Log in to a server

```bash
ssh ankush@192.168.64.20
```

`terraform output` prints the exact command for each server. You can also use the Proxmox web console (VM > Console) and log in with the user's password.

---

## Daily use

### Start and stop the lab

| | Command |
|---|---|
| Start | `utmctl start Proxmox-ARM64` (or open UTM and press Play), then wait about 1 min for `https://192.168.64.10:8006` |
| Stop | `ssh root@192.168.64.10 poweroff`, then quit UTM |

Proxmox must be running before you use Terraform or the dashboard. Stopping it frees its 6 GB of RAM. All VMs, the template and the state stay on disk, ready for next time.

### Common changes

Edit `config.yml`, run `terraform plan` to review, then `terraform apply`.

| You want to… | Do this in `config.yml` | Terraform does |
|---|---|---|
| Add a server | Copy a block; change `name`, `vm_id`, `ip` | Creates a new clone |
| Give it more CPU or RAM | Change `cpu` / `memory_mb` | Updates it in place |
| Grow its disk | Raise `disk_gb` | Grows the disk; cloud-init grows the filesystem |
| Change a password | Change it in `vm_passwords` (tfvars) | Updates cloud-init (takes effect after a reboot) |
| Remove a server | Delete its block | Destroys that VM |
| Remove everything | Run `terraform destroy` | Deletes all servers, the template and the image |

---

## Dashboard

A local web UI that does all of the above without editing files by hand.

Double-click `dashboard/start-dashboard.command`, or run `./dashboard/start-dashboard.command` in a terminal. It uses PowerShell 7. The first time, macOS may block it: right-click it, choose **Open**, then **Open** again.

It opens **http://localhost:8790**. Keep its window open while you use the page.

**Servers table.** Lists everything in `config.yml` with its live Proxmox status (running / stopped / not deployed). Click a row for details:

- uptime, CPU, memory and network;
- the SSH command;
- **Show password**, which hides it again after 30 s.

**+ Add server / Edit / Delete.** A form that checks every value before it writes `config.yml`. The password goes to `terraform.tfvars`, never to `config.yml`. **Save & Plan** and **Apply** also work right inside the form.

**Init / Validate / Plan / Apply / Output.** Run Terraform with live, colour-coded output. **Apply** is enabled only after a successful Plan, and only while the config is unchanged since that Plan, so you apply exactly what you reviewed. It warns when anything will be destroyed.

More detail: [dashboard/README.md](dashboard/README.md).

---

## Security and secrets

- **API token, not root.** Terraform uses `terraform@pve!tf` with the `TerraformProv` role. It holds only VM, datastore and SDN privileges.
- **`terraform.tfvars` holds secrets:** the API token and the server passwords. It is listed in `.gitignore`. A copy is committed in this **private** repo on purpose, so remove it from git before you ever make the repo public, and create a new token.
- **Passwords** are never in `config.yml`. Terraform marks them as *sensitive*, so they appear only with `terraform output -json vm_passwords`.
- **State** (`terraform/state/`) is local and git-ignored. It contains the full VM configuration, so keep it private. To manage the same VMs from another computer, copy the state file there as well. Without it, Terraform does not know the VMs exist.
- **The dashboard** listens on `localhost` only, and every change needs a random session token from the page.

---

## Troubleshooting and notes

| Problem | Cause and fix |
|---|---|
| `terraform plan` can't connect | Proxmox is not running. Start it with `utmctl start Proxmox-ARM64` and open `https://192.168.64.10:8006` to check. |
| `401 / permission denied` | Wrong or expired token, or the role is missing a privilege. Recreate the token (Step 3). |
| Server takes about 90 s to boot | Expected. Without nested KVM, servers run in emulation (`kvm = false`, CPU type `max`). |
| Dashboard memory card shows more than the VM's RAM | Expected under emulation. It is QEMU's own memory use, not a leak. |
| Proxmox VM boots into the installer again | The ISO is still attached. Remove it from the VM's drive in UTM. |
| Installer screen is blank | The UTM VM has no display. Add one in the VM's settings (Devices > Display). |
| Proxmox has a different IP range | UTM's shared network is usually `192.168.64.0/24`. Check the Mac's side with `ifconfig bridge100`, then adjust the IPs in tfvars and `config.yml`. |
| `brew install --cask powershell` fails | PowerShell is now a formula: `brew install powershell`. |
| macOS won't open `start-dashboard.command` | Right-click it, choose **Open**, then **Open** again; or run `chmod +x dashboard/start-dashboard.command`. |
| Server boots without network or hostname | The minimal Ubuntu kernel can't read an IDE CD-ROM, so the cloud-init drive must be on `scsi1`, as `server.tf` does. Don't move it to `ide2`. |
| A clone boots to a UEFI shell or not at all | Its `bios` / `machine` were reset. `server.tf` sets them explicitly (`ovmf`, `virt`), because the provider would otherwise default clones to SeaBIOS. |
| Plan wants to recreate existing VMs | The state file is missing. Copy `terraform/state/terraform.tfstate` from the computer that created them. |
