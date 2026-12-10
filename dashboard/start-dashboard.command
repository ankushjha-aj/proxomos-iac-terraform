#!/bin/bash
# Proxomos-IAC dashboard launcher for macOS / Linux.
# Needs PowerShell 7 (brew install --cask powershell) and Terraform (brew install hashicorp/tap/terraform).
# Double-click this file in Finder, or run:  ./start-dashboard.command [-Port 8791] [-ProjectDir ~/path]
cd "$(dirname "$0")" || exit 1
if ! command -v pwsh >/dev/null 2>&1; then
  echo "PowerShell 7 (pwsh) is not installed. Install it with:  brew install --cask powershell"
  read -r -p "Press Enter to close..." _
  exit 1
fi
if ! command -v terraform >/dev/null 2>&1; then
  echo "Warning: terraform is not on PATH. Install it with:  brew install hashicorp/tap/terraform"
fi
exec pwsh -NoLogo -NoProfile -File ./server.ps1 "$@"
