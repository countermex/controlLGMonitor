@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\scripts\Get-LGVcpValue.ps1" -VcpCode 0x60
