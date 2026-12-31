@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\scripts\Set-LG45GX950ADualMode.ps1" -Mode 37inch-165 -ApplyTiming %*
