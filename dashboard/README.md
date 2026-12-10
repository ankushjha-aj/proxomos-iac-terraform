# Proxomos-IAC Dashboard

A local web UI for the [proxomos-iac-terraform](../) project. It lets you add, edit and delete servers in `config.yml` and run Terraform (init, validate, plan, apply, output) from the browser, with live output.

It runs on the built-in **Windows PowerShell 5.1**, so no Python, Node or other installs are needed.

## Features

- **Overview**: server count, vCPU / RAM allocated against the Proxmox host, free storage, node status.
- **Servers**: everything in `config.yml`, with live Proxmox status (running / stopped / not deployed) and a one-click copy of the SSH command.
- **Add / Edit / Delete**: a side panel with name (= VM name and hostname), VM ID, IP, username, password, CPU, RAM and disk, plus quick presets. Values are checked before saving:
  - name, VM ID and IP must be unique;
  - reserved IPs are refused;
  - disks can grow but not shrink;
  - limits fit the host.
- **Passwords** are written to the git-ignored `terraform/terraform.tfvars` (`vm_passwords`), never to `config.yml`.
- **Configure → Plan → Apply** steps, with counts of resources to add, change and destroy. **Apply** only runs a fresh, successful plan, so you apply exactly what you reviewed. It asks for confirmation and warns when anything will be destroyed.
- Live, colour-coded Terraform output; light and dark themes.

## Setup

The dashboard expects the Terraform project (the folder with `config.yml` and `terraform/`).

**Option A**: clone it as `dashboard/` inside the Terraform repo (that folder is git-ignored there):

```powershell
git clone https://github.com/<you>/proxomos-iac-terraform.git Proxomos-IAC
cd Proxomos-IAC
git clone https://github.com/<you>/proxomos-iac-dashboard.git dashboard
```

**Option B**: keep it anywhere and point it at the project:

```powershell
start-dashboard.bat -ProjectDir C:\path\to\Proxomos-IAC
# or set it once:  setx PROXOMOS_IAC_DIR C:\path\to\Proxomos-IAC
```

## Run

Double-click `start-dashboard.bat`. It opens **http://localhost:8790**; keep its window open while you use the page.

Options: `-Port 8791` (another port), `-NoBrowser`, `-ProjectDir <path>`.

## Security

- Listens on `localhost` only, and refuses requests that use any other host name.
- Every change needs a random session token embedded in the page, so other websites can't trigger Terraform.
- It edits only `config.yml` and the `vm_passwords` block of `terraform.tfvars`, and runs only the five Terraform commands above.

## Files

| File | Purpose |
|---|---|
| `server.ps1` | Local HTTP API: reads and writes `config.yml` and passwords, runs Terraform, reads Proxmox status through the API token |
| `index.html` | The single-page UI |
| `start-dashboard.bat` | Double-click launcher |
