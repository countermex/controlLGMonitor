@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Set-LG45GX950ADualMode.ps1" -Mode off
if errorlevel 1 exit /b 1
timeout /t 2 /nobreak >nul
DisplaySwitch.exe /extend
timeout /t 2 /nobreak >nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Set-WindowsDisplayMode.ps1" -Width 5120 -Height 2160 -Frequency 165
