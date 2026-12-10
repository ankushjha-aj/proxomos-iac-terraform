@echo off
title Proxomos-IAC dashboard
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0server.ps1" %*
pause
