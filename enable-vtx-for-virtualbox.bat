@echo off
:: Stops Windows from loading its own hypervisor so VirtualBox gets full VT-x
:: (needed for Proxmox nested virtualization). Undo: run restore-windows-hypervisor.bat
net session >nul 2>&1 || (powershell -NoProfile -Command "Start-Process '%~f0' -Verb RunAs" & exit /b)
bcdedit /set hypervisorlaunchtype off
echo.
echo Done. Please REBOOT your PC now, then start the Proxmox VM in VirtualBox.
pause
