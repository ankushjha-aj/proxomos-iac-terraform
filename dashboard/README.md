# Proxomos-IAC Dashboard: Mac lab

A local web page for this project. With it you can:

- add, edit and delete servers in `config.yml`;
- set their passwords;
- run Terraform (init, validate, plan, apply, output) from the browser, with live output.

It runs on **PowerShell 7**, so no Python or Node is needed.

> This is the `mac` branch: Proxmox VE for arm64 in UTM on an Apple Silicon Mac. See the [main README](../README.md) for the lab itself.
> The `windows` branch has the same dashboard for the VirtualBox lab.

![Dashboard](../docs/dashboard-screens-new/01-overview-servers.png)

---

## Before you start

1. **Install the tools.**
   ```bash
   brew install powershell hashicorp/tap/terraform
   ```
2. **Start Proxmox.** Run `utmctl start Proxmox-ARM64`, then wait about 1 min. The page still opens if Proxmox is off, but live status is missing and Terraform cannot run.
3. **Fill in `terraform/terraform.tfvars`.** The dashboard reads Proxmox status with the same API token as Terraform, so `pve_endpoint` and `pve_api_token` must be set (see the main README, Step 4).

---

## Start and stop

| | How |
|---|---|
| Start | Double-click `dashboard/start-dashboard.command` in Finder, or run `./dashboard/start-dashboard.command` in a terminal |
| Open | It opens **http://localhost:8790** in your browser by itself |
| Stop | Close the terminal window, or press `Ctrl+C` in it |

Keep the terminal window open while you use the page.

The first time, macOS may block the file. Right-click it, choose **Open**, then **Open** again. If it says *permission denied*, run `chmod +x dashboard/start-dashboard.command`.

**Options**

```bash
./dashboard/start-dashboard.command -Port 8791                 # another port
./dashboard/start-dashboard.command -NoBrowser                 # don't open the browser
./dashboard/start-dashboard.command -ProjectDir ~/path/to/proj # another project folder
```

By default the dashboard uses the folder one level up: the one with `config.yml` and `terraform/`. You can also set the project folder with the `PROXOMOS_IAC_DIR` environment variable.

---

## What you can do

### Overview

Cards at the top show:

- the number of servers;
- vCPU and RAM allocated, against what the Proxmox host has;
- free storage;
- whether the Proxmox node is online.

Under software emulation the memory card can show more than a VM's RAM. That is QEMU's own memory use, not a leak.

### Servers table

The table lists everything in `config.yml`, with its live Proxmox status: **running**, **stopped** or **not deployed**. Click a row for the server's details:

- live uptime, CPU, memory and network;
- all its settings;
- the SSH command, for example `ssh ankush@192.168.64.20`, with one-click copy. The command follows `ssh_jump` in `terraform.tfvars`; on the Mac it is empty, so there is no jump host;
- **Show password**: the password you set, or Terraform's random one. It is fetched only when you click, and hidden again after 30 s.

### Add, edit and delete servers

**+ Add server** and **Edit** open a side panel with these fields:

- name, which becomes the VM name and the hostname;
- VM ID;
- IP;
- username and password;
- CPU, RAM and disk, with quick presets.

For a new server, the panel suggests the next free VM ID and IP in the gateway's network (for example `192.168.64.21/24`).

Every value is checked before saving:

| Field | Rule |
|---|---|
| Name | Lowercase letters, digits and `-`; at most 63 characters; unique |
| Username | A lowercase Linux user name; not `root` |
| VM ID | 100 to 999999; unique; not 9000 (the template) |
| IP | `address/prefix`, for example `192.168.64.21/24`; unique; in the gateway's `/24` network |
| Reserved IPs | `.0`, `.255`, the gateway (`192.168.64.1`) and the Proxmox host (`192.168.64.10`, taken from `pve_endpoint`) |
| CPU | 1 to 4 cores (the Proxmox VM has 4 vCPU) |
| RAM | 512 to 5120 MB |
| Disk | 8 to 100 GB; can grow, never shrink |
| Password | No line breaks or control characters |

**Save** writes `config.yml`. The password goes into the `vm_passwords` block of `terraform/terraform.tfvars`, never into `config.yml`:

- left blank on an existing server, the current password is kept;
- left blank on a new server, Terraform makes a random one.

**Save & Plan** and **Apply** also work right inside the panel.

**Delete** removes the server from `config.yml`. The VM itself is destroyed only when you run Plan and then Apply.

### Run Terraform

The buttons **Init**, **Validate**, **Plan**, **Apply** and **Output** run Terraform in `terraform/` and stream its output, colour-coded, into the page.

The steps run **Configure → Plan → Apply**:

- **Plan** shows how many resources will be added, changed and destroyed.
- **Apply** is enabled only after a successful Plan with changes, and only while `config.yml` is unchanged since that Plan. You therefore always apply exactly what you reviewed.
- **Apply** asks for confirmation, and adds a warning when the plan destroys anything.

The last run's output is kept in `dashboard/.run/job.log`, which is git-ignored.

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
| `pwsh: command not found`, or the launcher says PowerShell 7 is missing | `brew install powershell`. It is a formula now: `--cask` no longer works. |
| *terraform is not on PATH* | `brew install hashicorp/tap/terraform` |
| Every server shows *not deployed*, or there is no Proxmox status | Proxmox is off, or the token in `terraform.tfvars` is wrong. Start it with `utmctl start Proxmox-ARM64` and check `https://192.168.64.10:8006`. |
| Port 8790 is already in use | Another dashboard is still running: close its window. Or start with `-Port 8791`. |
| The page says *Forbidden* | Open it as `http://localhost:8790`, not `127.0.0.1`. |
| *IP must be in the gateway's network* | The IP has to share the first three numbers with `gateway` in `config.yml` (`192.168.64.x`). |

---

## Files

| File | Purpose |
|---|---|
| `server.ps1` | Local HTTP API: reads and writes `config.yml` and passwords, runs Terraform, reads Proxmox status through the API token |
| `index.html` | The single-page UI |
| `start-dashboard.command` | Double-click launcher for the Mac: checks for `pwsh` and `terraform`, then starts `server.ps1` |
| `start-dashboard.bat` | Windows launcher, kept for completeness; the Windows lab lives on the `windows` branch |
| `.run/job.log` | Output of the last Terraform run (created at run time, git-ignored) |
