@echo off

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\scripts\Set-LG45GX950AInput.ps1" -Target usbc
if errorlevel 1 exit /b 1
DisplaySwitch.exe /external
