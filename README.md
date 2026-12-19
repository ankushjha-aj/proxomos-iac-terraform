# Proxomos-IAC: Windows lab

Create, change and delete Ubuntu servers on a local **Proxmox VE** lab with **Terraform**, from one simple file (`config.yml`) or from a small web dashboard.

You describe the servers you want (name, VM ID, IP, user, CPU, RAM, disk). Terraform then builds them on Proxmox and keeps them in line with that description:

- **Add** a server: add an entry.
- **Resize** a server: change its numbers.
- **Delete** a server: remove its entry.

Run `terraform apply` after each change.

> **Branches.** This is the `windows` branch: Proxmox VE (x86) in VirtualBox on a Windows laptop.
> For Proxmox for arm64 in UTM on an Apple Silicon Mac, use the `mac` branch.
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

1. **Image.** Proxmox downloads the Ubuntu 24.04 *minimal* cloud image (amd64, pinned release) and checks its SHA256. This happens only on the first run.
2. **Template.** Terraform builds a template VM (VMID 9000) from the image once. It uses machine `q35`, CPU type `host`, virtio-scsi, a cloud-init drive and the QEMU guest agent.
3. **Servers.** For every entry in `config.yml`, Terraform makes a **linked clone** of the template. It then sets the CPU, RAM, disk size and static IP. cloud-init configures the rest on first boot:
   - hostname = server name;
   - your user and password;
   - your SSH public key;
   - DNS.
4. **State.** Terraform records what it built in `terraform\state\terraform.tfstate`. Later runs change only what differs from `config.yml`:
   - a new entry is created;
   - a changed entry is updated in place;
   - a removed entry is destroyed.

---

## The lab

| Layer | Details |
|---|---|
| Host | Windows 10 laptop, VirtualBox 7.2 |
| Proxmox | Proxmox VE 9.3 (x86) in a VirtualBox VM: 6 GB RAM, 2 vCPU, nested VT-x on, NAT network |
| Proxmox address | Web UI `https://localhost:8006`, SSH `ssh -p 2222 root@127.0.0.1` (VirtualBox NAT port forwards). Inside the NAT, Proxmox is `10.0.2.15`. |
| Server network | `10.0.2.0/24` inside VirtualBox NAT. Gateway `10.0.2.2`, DNS `10.0.2.3`. Servers from `10.0.2.20` up. |
| SSH to a server | Through Proxmox as a jump host: `ssh -J root@127.0.0.1:2222 ankush@10.0.2.20` |
| Terraform | 1.10 or later, `bpg/proxmox` provider 0.125, local state |

The servers sit behind VirtualBox NAT, so the laptop cannot reach them directly. SSH goes through the Proxmox host (`-J`), which is on the same network as the servers.

---

## Repository layout

| Path | Purpose |
|---|---|
| `config.yml` | **The server list.** Defaults, plus one entry per server: `name` (= hostname), `vm_id`, `ip`, `username`, `cpu`, `memory_mb`, `disk_gb` |
| `terraform\versions.tf` | Terraform and provider versions; local state in `terraform\state\` |
| `terraform\providers.tf` | Proxmox API endpoint and token |
| `terraform\variables.tf` | Every tunable value, with defaults (endpoint, datastores, bridge, image, DNS, SSH key) |
| `terraform\image.tf` | Proxmox downloads and checks the Ubuntu cloud image |
| `terraform\template.tf` | The template VM (9000) |
| `terraform\server.tf` | One VM per `config.yml` entry, cloned from the template and configured by cloud-init |
| `terraform\outputs.tf` | Per-server summary with the SSH command; passwords (sensitive) |
| `terraform\terraform.tfvars` | **Secrets**: API token and per-server passwords. Template: `terraform.tfvars.example` |
| `dashboard\` | Local web UI. See [dashboard/README.md](dashboard/README.md) |
| `docs\` | Full guide (PDF / Word) and dashboard screenshots |
| `enable-vtx-for-virtualbox.bat` | Turns the Windows hypervisor off, so VirtualBox can give Proxmox nested VT-x |
| `restore-windows-hypervisor.bat` | Turns it back on (needed for WSL 2, Docker Desktop, Hyper-V) |

---

## Prerequisites

| Tool | Install (PowerShell, or from the website) |
|---|---|
| Git | `winget install Git.Git` |
| Terraform ≥ 1.10 | `winget install Hashicorp.Terraform` |
| VirtualBox 7.2 | `winget install Oracle.VirtualBox` |
| PowerShell (for the dashboard) | Built in: Windows PowerShell 5.1 |
| OpenSSH client | Built in on Windows 10/11 (`ssh`, `ssh-keygen`) |
| SSH key | `ssh-keygen -t ed25519` (creates `C:\Users\<you>\.ssh\id_ed25519.pub`) |
| Proxmox ISO | The x86 Proxmox VE 9.3 ISO from proxmox.com. Check its SHA256 against the published value. |

Terraform copies `~\.ssh\id_ed25519.pub` into every server, so the key must exist before the first apply.

**Hardware.** Proxmox needs at least 6 GB of RAM and about 64 GB of disk. Plan for a laptop with 16 GB of RAM and a CPU with VT-x / AMD-V enabled in the BIOS.

---

## Setup, step by step

### Step 1: Let VirtualBox use nested virtualisation

Windows' own hypervisor (Hyper-V, also used by WSL 2 and Docker Desktop) hides VT-x from VirtualBox. Without VT-x, Proxmox cannot run its VMs fast.

1. Right-click `enable-vtx-for-virtualbox.bat` and choose **Run as administrator**.
2. Reboot.

To undo it later, run `restore-windows-hypervisor.bat` as administrator and reboot.

### Step 2: Create the Proxmox VM in VirtualBox

1. Create a new VM:
   - type Linux, Debian 64-bit;
   - 6 GB RAM, 2 vCPU;
   - a 64 GB disk;
   - network **NAT**;
   - attach the Proxmox ISO.
2. Turn nested VT-x on. With the VM powered off, run in PowerShell (`"Proxmox"` is the VM's name in VirtualBox; `VBoxManage` is in `C:\Program Files\Oracle\VirtualBox`):
   ```powershell
   VBoxManage modifyvm "Proxmox" --nested-hw-virt on
   ```
3. Add the NAT port forwards, for the web UI and SSH:
   ```powershell
   VBoxManage modifyvm "Proxmox" --natpf1 "pve-web,tcp,127.0.0.1,8006,,8006"
   VBoxManage modifyvm "Proxmox" --natpf1 "pve-ssh,tcp,127.0.0.1,2222,,22"
   ```
4. Start the VM and install Proxmox:
   - IP `10.0.2.15/24`;
   - gateway `10.0.2.2`;
   - DNS `10.0.2.3`;
   - hostname `pve.<domain>`.
5. Remove the ISO from the VM.
6. Open `https://localhost:8006`. The certificate is self-signed, so the browser warns once.

### Step 3: Create the Terraform user and token on Proxmox

Terraform never uses root. Log in with `ssh -p 2222 root@127.0.0.1` (or use the web UI shell) and run:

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

To let SSH through the jump host use your key instead of the root password, add your public key to Proxmox:

```powershell
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh -p 2222 root@127.0.0.1 "cat >> ~/.ssh/authorized_keys"
```

### Step 4: Get the code and fill in `terraform.tfvars`

```powershell
git clone -b windows https://github.com/ankushjha-aj/proxomos-iac-terraform.git
cd proxomos-iac-terraform
copy terraform\terraform.tfvars.example terraform\terraform.tfvars    # if you don't have one yet
```

```hcl
pve_endpoint  = "https://localhost:8006/"
pve_api_token = "terraform@pve!tf=<secret>"
pve_node      = "pve"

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
  gateway: 10.0.2.2
  tags: [terraform, ubuntu]

servers:
  - name: ankush-web-1         # VM name and hostname: lowercase, digits, "-"
    vm_id: 101                 # unique
    ip: 10.0.2.20/24           # unique
    disk_gb: 40                # any field here overrides the default

  - name: ankush-web-2
    vm_id: 102
    ip: 10.0.2.21/24
```

Rules, which the dashboard also checks:

- name, VM ID and IP must be unique;
- these IPs are reserved and refused: `10.0.2.0`, `.1`, `.2` (gateway), `.3` (DNS), `.15` (Proxmox) and `.255`;
- disks can grow but never shrink.

### Step 6: Build everything with Terraform

```powershell
cd terraform
terraform init        # first time only: downloads the Proxmox provider
terraform plan        # shows what will be created / changed / destroyed
terraform apply       # type "yes": image -> template -> servers
terraform output      # per-server summary with the SSH command
```

The first apply takes about 3 minutes, mostly for the image download. Running `terraform plan` afterwards should print **"No changes"**, which means the servers match the code.

### Step 7: Log in to a server

```powershell
ssh -J root@127.0.0.1:2222 ankush@10.0.2.20
```

The first hop is Proxmox (your key, or the root password). The second hop is the server, with the SSH key Terraform installed. `terraform output` prints the exact command for each server.

You can also use the Proxmox web console (VM > Console) and log in with the user's password.

---

## Daily use

### Start and stop the lab

| Start | Stop |
|---|---|
| Start the Proxmox VM in VirtualBox (Normal or Headless start), then wait about 1 min for `https://localhost:8006` | `ssh -p 2222 root@127.0.0.1 poweroff`, or ACPI shutdown in VirtualBox |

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

Double-click `dashboard\start-dashboard.bat`. It uses the built-in Windows PowerShell 5.1, so no Python or Node is needed. It opens **http://localhost:8790**. Keep its window open while you use the page.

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
- **State** (`terraform\state\`) is local and git-ignored. It contains the full VM configuration, so keep it private. To manage the same VMs from another computer, copy the state file there as well. Without it, Terraform does not know the VMs exist.
- **The dashboard** listens on `localhost` only, and every change needs a random session token from the page.

---

## Troubleshooting and notes

| Problem | Cause and fix |
|---|---|
| `terraform plan` can't connect | The Proxmox VM is not running, or the `8006` port forward is missing. Start it and open `https://localhost:8006` to check. |
| `401 / permission denied` | Wrong or expired token, or the role is missing a privilege. Recreate the token (Step 3). |
| Proxmox says KVM is not available, or VMs are very slow | VirtualBox has no nested VT-x. Run `enable-vtx-for-virtualbox.bat` as administrator, reboot, and check `--nested-hw-virt on`. |
| WSL 2 or Docker Desktop stopped working | `enable-vtx-for-virtualbox.bat` turned the Windows hypervisor off. Run `restore-windows-hypervisor.bat` and reboot when you need them; run the enable script again for the lab. |
| SSH to `localhost` fails | The VirtualBox port forward listens on IPv4 only. Use `127.0.0.1`. |
| Server boots without network or hostname | The minimal Ubuntu kernel can't read an IDE CD-ROM, so the cloud-init drive must be on `scsi1`, as `server.tf` does. Don't move it to `ide2`. |
| Plan wants to recreate existing VMs | The state file is missing. Copy `terraform\state\terraform.tfstate` from the computer that created them. |
