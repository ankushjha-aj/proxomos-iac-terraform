@echo off
:: Reverts enable-vtx-for-virtualbox.bat (re-enables Hyper-V / WSL2 / Memory Integrity support)
net session >nul 2>&1 || (powershell -NoProfile -Command "Start-Process '%~f0' -Verb RunAs" & exit /b)
bcdedit /set hypervisorlaunchtype auto
echo.
echo Done. Reboot to apply.
pause
