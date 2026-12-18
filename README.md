# Proxomos-IAC

Create, change and delete Ubuntu servers on a local **Proxmox VE** lab with **Terraform**, from one simple file (`config.yml`) or from a small web dashboard.

You describe the servers you want (name, VM ID, IP, user, CPU, RAM, disk). Terraform then builds them on Proxmox and keeps them in line with that description:

- **Add** a server: add an entry.
- **Resize** a server: change its numbers.
- **Delete** a server: remove its entry.

Run `terraform apply` after each change.

![Dashboard](docs/dashboard-screens-new/01-overview-servers.png)

---

## Contents

1. [How it works](#how-it-works)
2. [The two lab setups](#the-two-lab-setups)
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
 (servers)    │                      Proxmox VE (API on :8006)
              ├──►  Terraform  ──►  ┌───────────────────────────────────────────────────────────┐
 terraform.   │    (bpg/proxmox)    │ 1. Image     Ubuntu 24.04 minimal cloud image,              │
 tfvars ──────┘                     │              downloaded by Proxmox, SHA256-checked          │
 (API token,                        │ 2. Template  VMID 9000, built once from the image           │
  passwords)                        │ 3. Servers   one linked clone per config.yml entry,          │
                                    │              set up on first boot by cloud-init             │
        ▲                           │              (hostname, user, password, SSH key, IP, DNS)    │
        │                           └───────────────────────────────────────────────────────────┘
   Dashboard (localhost:8790)
   edits config.yml and passwords, runs Terraform
```

When you run `terraform apply`:

1. **Image.** Proxmox downloads the Ubuntu 24.04 *minimal* cloud image and checks its SHA256. This happens only on the first run.
2. **Template.** Terraform builds a template VM (VMID 9000) from the image once. It uses virtio-scsi, a cloud-init drive and the QEMU guest agent.
3. **Servers.** For every entry in `config.yml`, Terraform makes a **linked clone** of the template. It then sets the CPU, RAM, disk size and static IP. cloud-init configures the rest on first boot:
   - hostname = server name;
   - your user and password;
   - your SSH public key;
   - DNS.
4. **State.** Terraform records what it built in `terraform/state/terraform.tfstate`. Later runs change only what differs from `config.yml`:
   - a new entry is created;
   - a changed entry is updated in place;
   - a removed entry is destroyed.

---

## The two lab setups

The same code runs on two labs. A few variables in `terraform.tfvars` select which one.

| | **Windows lab** (original) | **Mac lab** (Apple Silicon) |
|---|---|---|
| Host | Windows 10 laptop, VirtualBox 7.2 | MacBook Air M2 16 GB, macOS 26, UTM 5 |
| Proxmox | Proxmox VE 9.3 **x86**, 6 GB RAM, 2 vCPU, nested VT-x | Proxmox VE 9.3 **arm64**, 6 GB RAM, 4 vCPU, 64 GB disk |
| Proxmox address | `https://localhost:8006`, SSH `ssh -p 2222 root@127.0.0.1` (NAT port forwards) | `https://192.168.64.10:8006`, SSH `ssh root@192.168.64.10` |
| Server network | `10.0.2.0/24`, gateway `10.0.2.2`, behind NAT | `192.168.64.0/24` (UTM *Shared* network), gateway and DNS `192.168.64.1` |
| SSH to a server | Through Proxmox: `ssh -J root@127.0.0.1:2222 ankush@10.0.2.20` | Direct: `ssh ankush@192.168.64.20` |
| Speed | Hardware virtualisation (KVM) | No nested KVM on M1/M2: software emulation, about 90 s to boot a server |
| tfvars | Defaults (`vm_arch = "amd64"`, `kvm = true`) | `vm_arch = "arm64"`, `kvm = false`, `ssh_jump = ""`, `dns_servers` |

Why the Mac needs its own setup:

- The x86 Proxmox ISO does not boot on Apple Silicon, and VirtualBox on Apple Silicon runs only ARM guests. The Mac therefore runs the official **Proxmox VE for arm64** in UTM.
- The M1/M2 chip cannot pass virtualisation through to a VM. Proxmox therefore has no `/dev/kvm`, and its servers run in emulation.

---

## Repository layout

| Path | Purpose |
|---|---|
| `config.yml` | **The server list.** Defaults, plus one entry per server: `name` (= hostname), `vm_id`, `ip`, `username`, `cpu`, `memory_mb`, `disk_gb` |
| `terraform/versions.tf` | Terraform and provider versions; local state in `terraform/state/` |
| `terraform/providers.tf` | Proxmox API endpoint and token |
| `terraform/variables.tf` | Every tunable value, with defaults |
| `terraform/locals.tf` | Per-architecture settings: Ubuntu image, machine type, BIOS, CPU type (amd64 / arm64), SSH command |
| `terraform/image.tf` | Proxmox downloads and checks the Ubuntu cloud image |
| `terraform/template.tf` | The template VM (9000); on the Mac, also turns KVM off for it |
| `terraform/server.tf` | One VM per `config.yml` entry, cloned from the template and configured by cloud-init |
| `terraform/outputs.tf` | Per-server summary with the SSH command; passwords (sensitive) |
| `terraform/terraform.tfvars` | **Secrets and lab settings**: API token, Proxmox address, passwords, arm64 switches. Template: `terraform.tfvars.example` |
| `dashboard/` | Local web UI. See [dashboard/README.md](dashboard/README.md) |
| `docs/` | Full guide (PDF / Word) and dashboard screenshots |
| `enable-vtx-for-virtualbox.bat`, `restore-windows-hypervisor.bat` | Windows only: turn the Windows hypervisor off and on, so VirtualBox can give Proxmox nested VT-x |

---

## Prerequisites

**On your computer**

| Tool | Windows | Mac |
|---|---|---|
| Git | git-scm.com | `brew install git` |
| Terraform ≥ 1.10 | hashicorp.com | `brew install hashicorp/tap/terraform` |
| PowerShell (for the dashboard) | Built in (5.1) | `brew install powershell` (7.x) |
| Hypervisor for Proxmox | VirtualBox 7.2 | UTM: `brew install --cask utm` |
| SSH key | `ssh-keygen -t ed25519` | `ssh-keygen -t ed25519` |

Terraform copies `~/.ssh/id_ed25519.pub` into every server, so the key must exist before the first apply.

**Hardware.** Proxmox needs at least 6 GB of RAM and about 64 GB of disk. Plan for a host with 16 GB of RAM.

**Proxmox ISO**

- Windows: the x86 ISO from proxmox.com.
- Mac: `proxmox-ve_9.3-1-arm64.iso`.

Always check the SHA256 against the published value. A mirror is fine if the official server is slow, because the checksum proves the file is identical.

---

## Setup, step by step

### Step 1: Install Proxmox

**Windows (VirtualBox)**

1. Run `enable-vtx-for-virtualbox.bat` as administrator and reboot. This lets VirtualBox offer nested VT-x.
2. Create the VM: 6 GB RAM, 2 vCPU, nested VT-x on, NAT network.
3. Add port forwards: host `8006` to guest `8006` (web UI), and host `2222` to guest `22` (SSH).
4. Install Proxmox from the x86 ISO.
5. Check that `https://localhost:8006` opens.

**Mac (UTM)**

1. In UTM, create a VM with Virtualize > Linux:
   - 4 vCPU, 6144 MB RAM, a 64 GB VirtIO disk;
   - network mode **Shared**;
   - attach the arm64 ISO;
   - add a display if you want the graphical installer.
2. Install Proxmox with these settings:
   - filesystem **ext4**;
   - hostname `pve.<domain>`;
   - IP `192.168.64.10/24`;
   - gateway and DNS `192.168.64.1`.
3. Shut the VM down, remove the ISO from it, and start it again.
4. Check that `https://192.168.64.10:8006` opens. The certificate is self-signed, so the browser warns once.

### Step 2: Create the Terraform user and token on Proxmox

Terraform never uses root. On the Proxmox shell, as root, run:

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

The last command prints the token secret **once**. Copy it into `terraform.tfvars` as `pve_api_token = "terraform@pve!tf=<secret>"`.

### Step 3: Get the code and fill in `terraform.tfvars`

```bash
git clone https://github.com/ankushjha-aj/proxomos-iac-terraform.git
cd proxomos-iac-terraform
cp terraform/terraform.tfvars.example terraform/terraform.tfvars    # if you don't have one yet
```

**Windows lab**

```hcl
pve_endpoint  = "https://localhost:8006/"
pve_api_token = "terraform@pve!tf=<secret>"
pve_node      = "pve"
vm_passwords  = { "ankush-web-1" = "<password>" }   # optional, one per server
```

**Mac lab**

```hcl
pve_endpoint  = "https://192.168.64.10:8006/"
pve_api_token = "terraform@pve!tf=<secret>"
pve_node      = "pve"

vm_arch     = "arm64"                      # arm64 Ubuntu image, UEFI, machine "virt"
kvm         = false                        # no nested KVM on M1/M2: software emulation
ssh_jump    = ""                           # servers are reachable directly, no jump host
dns_servers = ["192.168.64.1", "8.8.8.8"]

vm_passwords = { "ankush-web-1" = "<password>" }
```

A server with no entry in `vm_passwords` gets a random password. Show it with `terraform output -json vm_passwords`.

### Step 4: Describe your servers in `config.yml`

```yaml
defaults:
  username: ankush
  cpu: 1
  memory_mb: 1024
  disk_gb: 10
  gateway: 192.168.64.1        # Windows lab: 10.0.2.2
  tags: [terraform, ubuntu]

servers:
  - name: ankush-web-1         # VM name and hostname: lowercase, digits, "-"
    vm_id: 101                 # unique
    ip: 192.168.64.20/24       # unique, same /24 as the gateway (Windows lab: 10.0.2.20/24)
    disk_gb: 20                # any field here overrides the default
```

Rules, which the dashboard also checks:

- name, VM ID and IP must be unique;
- these IPs are reserved and refused: the gateway, Proxmox's own IP, `.0` and `.255`;
- disks can grow but never shrink.

### Step 5: Build everything with Terraform

```bash
cd terraform
terraform init        # first time only: downloads the Proxmox provider
terraform plan        # shows what will be created / changed / destroyed
terraform apply       # type "yes": image -> template -> servers
terraform output      # per-server summary with the SSH command
```

The first apply takes a few minutes, mostly for the image download. Running `terraform plan` afterwards should print **"No changes"**, which means the servers match the code.

### Step 6: Log in to a server

```bash
ssh ankush@192.168.64.20                         # Mac lab
ssh -J root@127.0.0.1:2222 ankush@10.0.2.20      # Windows lab (through Proxmox)
```

`terraform output` prints the exact command for each server. You can also use the Proxmox web console (VM > Console) with the user's password.

---

## Daily use

### Start and stop the lab

| | Start | Stop |
|---|---|---|
| Mac | `utmctl start Proxmox-ARM64` (or open UTM and press Play), then wait about 1 min | `ssh root@192.168.64.10 poweroff`, then quit UTM |
| Windows | Start the Proxmox VM in VirtualBox | Shut it down from Proxmox, or ACPI shutdown in VirtualBox |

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

- **Windows:** double-click `dashboard\start-dashboard.bat`.
- **Mac:** double-click `dashboard/start-dashboard.command`, or run it from a terminal. The first time, macOS may block it: right-click it, then choose **Open**.

It opens **http://localhost:8790**. Keep its window open while you use the page.

**Servers table.** Lists everything in `config.yml` with its live Proxmox status (running / stopped / not deployed). Click a row for details:

- uptime, CPU, memory and network;
- the SSH command;
- **Show password**, which hides it again after 30 s.

**+ Add server / Edit / Delete.** A form that checks every value before it writes `config.yml`. The password goes to `terraform.tfvars`, never to `config.yml`.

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
| `terraform plan` can't connect | Proxmox is not running, or `pve_endpoint` is wrong. Start the lab and open the web UI to check. |
| `401 / permission denied` | Wrong or expired token, or the role is missing a privilege. Recreate the token (Step 2). |
| Server boots without network or hostname | The minimal Ubuntu kernel can't read an IDE CD-ROM, so the cloud-init drive must be on `scsi1`, as `server.tf` does. Don't move it to `ide2`. |
| Mac: server takes about 90 s to boot | Expected. Without nested KVM, servers run in emulation (`kvm = false`, CPU type `max`). |
| Mac: memory card shows more than the VM's RAM | Expected under emulation. It is QEMU's own memory use, not a leak. |
| Windows: SSH to `localhost` fails | The VirtualBox port forward listens on IPv4 only. Use `127.0.0.1`. |
| Windows: VirtualBox offers no nested VT-x | Run `enable-vtx-for-virtualbox.bat` and reboot. `restore-windows-hypervisor.bat` undoes it. |
| Plan wants to recreate existing VMs | The state file is missing. Copy `terraform/state/terraform.tfstate` from the computer that created them. |

**What `vm_arch = "arm64"` and `kvm = false` change** (see `terraform/locals.tf`):

- the arm64 Ubuntu image;
- machine `virt` with UEFI (`ovmf` plus an EFI disk) instead of `q35` with SeaBIOS;
- CPU type `max` instead of `host`;
- a `terraform_data.template_no_kvm` step that sets `kvm: 0` on the template through the Proxmox API (the provider has no setting for it), so every clone starts without KVM.
