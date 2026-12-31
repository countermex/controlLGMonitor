@echo off

DisplaySwitch.exe /extend
timeout /t 2 /nobreak >nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\scripts\Set-LG45GX950AInput.ps1" -Target dp
