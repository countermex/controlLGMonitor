@echo off
DisplaySwitch.exe /external
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\scripts\Set-LG45GX950AInput.ps1" -Target hdmi1
