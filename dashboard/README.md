# Proxomos-IAC Dashboard: Windows lab

A local web page for this project. With it you can:

- add, edit and delete servers in `config.yml`;
- set their passwords;
- run Terraform (init, validate, plan, apply, output) from the browser, with live output.

It runs on the **Windows PowerShell 5.1** that comes with Windows, so nothing else needs installing: no Python, no Node.

> This is the `windows` branch: Proxmox VE (x86) in VirtualBox on a Windows laptop. See the [main README](../README.md) for the lab itself.
> The `mac` branch has the same dashboard for the Apple Silicon lab.

![Dashboard](../docs/dashboard-screens-new/01-overview-servers.png)

---

## Before you start

1. **Install Terraform** and make sure `terraform` works in a new PowerShell window:
   ```powershell
   winget install Hashicorp.Terraform
   ```
2. **Start Proxmox.** Start the Proxmox VM in VirtualBox, then wait about 1 min. The page still opens if Proxmox is off, but live status is missing and Terraform cannot run.
3. **Fill in `terraform\terraform.tfvars`.** The dashboard reads Proxmox status with the same API token as Terraform, so `pve_endpoint` (`https://localhost:8006/`) and `pve_api_token` must be set (see the main README, Step 4).

---

## Start and stop

| | How |
|---|---|
| Start | Double-click `dashboard\start-dashboard.bat` |
| Open | It opens **http://localhost:8790** in your browser by itself |
| Stop | Close the black PowerShell window, or press `Ctrl+C` in it |

Keep the PowerShell window open while you use the page.

The launcher runs PowerShell with `-ExecutionPolicy Bypass`, so Windows' script policy does not block it.

**Options.** Run from a command prompt in the `dashboard` folder:

```bat
start-dashboard.bat -Port 8791                              :: another port
start-dashboard.bat -NoBrowser                              :: don't open the browser
start-dashboard.bat -ProjectDir C:\path\to\proxomos-iac     :: another project folder
```

By default the dashboard uses the folder one level up: the one with `config.yml` and `terraform\`. You can also set the project folder with the `PROXOMOS_IAC_DIR` environment variable.

---

## What you can do

### Overview

Cards at the top show:

- the number of servers;
- vCPU and RAM allocated, against what the Proxmox host has;
- free storage;
- whether the Proxmox node is online.

### Servers table

The table lists everything in `config.yml`, with its live Proxmox status: **running**, **stopped** or **not deployed**. Click a row for the server's details:

- live uptime, CPU, memory and network;
- all its settings;
- the SSH command, with one-click copy. The servers sit behind VirtualBox NAT, so it goes through Proxmox as a jump host: `ssh -J root@127.0.0.1:2222 ankush@10.0.2.20`;
- **Show password**: the password you set, or Terraform's random one. It is fetched only when you click, and hidden again after 30 s.

### Add, edit and delete servers

**+ Add server** and **Edit** open a side panel with these fields:

- name, which becomes the VM name and the hostname;
- VM ID;
- IP;
- username and password;
- CPU, RAM and disk, with quick presets.

For a new server, the panel suggests the next free VM ID and IP (for example `10.0.2.21/24`).

Every value is checked before saving:

| Field | Rule |
|---|---|
| Name | Lowercase letters, digits and `-`; at most 63 characters; unique |
| Username | A lowercase Linux user name; not `root` |
| VM ID | 100 to 999999; unique; not 9000 (the template) |
| IP | `address/prefix`, for example `10.0.2.21/24`; unique |
| Reserved IPs | `10.0.2.0`, `.1`, `.2` (gateway), `.3` (DNS), `.15` (Proxmox host), `.255` |
| CPU | 1 or 2 cores (the Proxmox VM has 2) |
| RAM | 512 to 5120 MB (the Proxmox VM has about 5.8 GB) |
| Disk | 8 to 100 GB; can grow, never shrink |
| Password | No line breaks or control characters |

**Save** writes `config.yml`. The password goes into the `vm_passwords` block of `terraform\terraform.tfvars`, never into `config.yml`:

- left blank on an existing server, the current password is kept;
- left blank on a new server, Terraform makes a random one.

**Save & Plan** and **Apply** also work right inside the panel.

**Delete** removes the server from `config.yml`. The VM itself is destroyed only when you run Plan and then Apply.

### Run Terraform

The buttons **Init**, **Validate**, **Plan**, **Apply** and **Output** run Terraform in `terraform\` and stream its output, colour-coded, into the page.

The steps run **Configure → Plan → Apply**:

- **Plan** shows how many resources will be added, changed and destroyed.
- **Apply** is enabled only after a successful Plan with changes, and only while `config.yml` is unchanged since that Plan. You therefore always apply exactly what you reviewed.
- **Apply** asks for confirmation, and adds a warning when the plan destroys anything.

The last run's output is kept in `dashboard\.run\job.log`, which is git-ignored.

### Other

- Light and dark themes: it follows the system setting, and the moon / sun button switches it.

---

## Security

- **Local only.** The dashboard listens on `localhost`, and refuses any request that uses another host name.
- **Session token.** Every change needs a random session token embedded in the page, so other websites cannot trigger Terraform.
- **Narrow scope.** It edits only `config.yml` and the `vm_passwords` block of `terraform.tfvars`. It runs only the five Terraform commands above.
- **Passwords** travel only on request (Show password) and are never kept in the page.

---

## Troubleshooting

| Problem | Fix |
|---|---|
| *terraform is not recognized* in the output | Terraform is not on `PATH`. Install it (`winget install Hashicorp.Terraform`) and open a new window. |
| Every server shows *not deployed*, or there is no Proxmox status | Proxmox is off, or the token in `terraform.tfvars` is wrong. Start the VM in VirtualBox and check `https://localhost:8006`. |
| Port 8790 is already in use | Another dashboard is still running: close its window. Or start with `-Port 8791`. |
| The page says *Forbidden* | Open it as `http://localhost:8790`, not `127.0.0.1`. |
| *IP is reserved* | Pick an address from `10.0.2.20` up that no other server uses. |

---

## Files

| File | Purpose |
|---|---|
| `server.ps1` | Local HTTP API: reads and writes `config.yml` and passwords, runs Terraform, reads Proxmox status through the API token |
| `index.html` | The single-page UI |
| `start-dashboard.bat` | Double-click launcher for Windows (Windows PowerShell 5.1) |
| `start-dashboard.command` | Mac / Linux launcher (PowerShell 7), kept for completeness; the Mac lab lives on the `mac` branch |
| `.run\job.log` | Output of the last Terraform run (created at run time, git-ignored) |
