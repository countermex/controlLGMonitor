@echo off

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Set-LG45GX950AInput.ps1" -Target usbc
DisplaySwitch.exe /external
