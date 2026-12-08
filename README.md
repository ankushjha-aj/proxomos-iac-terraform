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

The dashboard is a separate repo, **proxomos-iac-dashboard**. Clone it into this folder as `dashboard/` (git-ignored here):

```powershell
git clone https://github.com/<you>/proxomos-iac-dashboard.git dashboard
```

Then double-click `dashboard\start-dashboard.bat`. It opens **http://localhost:8790**. Keep its window open while you use the page.

- **Servers table**: everything in `config.yml`, with live Proxmox status (running / stopped / not deployed).
- **+ Add server / Edit / Delete**: a form for name (= hostname), VM ID, IP, user, CPU, RAM, disk and password. Values are checked before saving: unique name, VMID and IP, no reserved IPs, no disk shrink, and limits that fit the host. Saving writes `config.yml`; the password goes into `terraform.tfvars` (blank = keep current, or random for a new server).
- **Init / Validate / Plan / Apply / Output**: run Terraform with live, colour-coded output. **Apply** is enabled only after a successful Plan with changes, and only while the config is unchanged since that Plan, so you always apply exactly what you reviewed. It asks for confirmation and warns when the plan destroys anything.
- Local only: bound to `localhost`; every change needs a session token from the page.
- Runs on built-in Windows PowerShell: no Python or Node needed.

## Notes

- The minimal Ubuntu image uses a cut-down kernel that cannot read an IDE CD-ROM. The cloud-init drive is therefore attached as `scsi1`; with Proxmox's default (`ide2`) the VM boots without network or hostname.
- Use `127.0.0.1`, not `localhost`, for SSH: the VirtualBox port forward listens on IPv4 only.
- `enable-vtx-for-virtualbox.bat` and `restore-windows-hypervisor.bat` switch the Windows hypervisor off and on again, so VirtualBox can offer nested VT-x.
