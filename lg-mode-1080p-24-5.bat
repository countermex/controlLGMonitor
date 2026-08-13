@echo off
rem Captured from the monitor while it was in the desired 24.5-inch 1080p Dual Mode state.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Set-LG45GX950ADualMode.ps1" -VcpCode 0xF4 -Value 7
timeout /t 1 /nobreak >nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Set-LG45GX950ADualMode.ps1" -Mode on
timeout /t 2 /nobreak >nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Set-WindowsDisplayMode.ps1" -Width 1920 -Height 1080 -Frequency 330
