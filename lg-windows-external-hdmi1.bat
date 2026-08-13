@echo off
DisplaySwitch.exe /external
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Set-LG45GX950AInput.ps1" -Target hdmi1
