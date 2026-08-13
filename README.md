# LG 45GX950A Control Scripts

This folder contains local scripts for controlling an LG 45GX950A monitor from Windows without using a downloaded release executable.

The scripts auto-detect whether the LG monitor is currently exposed as `\\.\DISPLAY1`, `\\.\DISPLAY2`, or another Windows display number. Run `lg-detect-display.bat` to see the candidates and the display that will be selected.

## Main PowerShell Scripts

| File | Description |
| --- | --- |
| `Set-LG45GX950ADualMode.ps1` | Sends standard DDC/CI VCP commands through Windows Dxva2. Used for LG Dual Mode: `VCP 0xB1 = 8448` turns Dual Mode on, and `VCP 0xB1 = 8704` returns to normal/native mode. Also supports `-ListMonitors`, `-WhatIf`, and raw `-VcpCode`/`-Value` testing. |
| `Set-LG45GX950AInput.ps1` | Switches LG inputs using NVIDIA NvAPI raw I2C because this monitor uses LG's alternate input-switching path. Supports `hdmi1`, `hdmi2`, `dp`, and `usbc`. Requires an NVIDIA GPU and driver. Also supports `-ListCodes`, `-WhatIf`, and `-CompileOnly`. |
| `Set-WindowsDisplayMode.ps1` | Sets the Windows display mode for a target display using `ChangeDisplaySettingsEx`. Used by the 1080p 24.5-inch and 5K2K wrappers. |
| `Resolve-LG45GX950ADisplay.ps1` | Auto-detects the LG display by scoring Windows display modes such as `5120x2160` and `1920x1080` high-refresh modes. |

## Dual Mode Wrappers

| File | Description |
| --- | --- |
| `lg-dual-mode.bat` | Generic wrapper for `Set-LG45GX950ADualMode.ps1`. Example: `lg-dual-mode.bat -Mode on -WhatIf`. |
| `lg-detect-display.bat` | Shows which Windows display number the scripts will auto-select for the LG monitor. |
| `lg-dual-mode-on.bat` | Auto-detects the LG display and turns LG Dual Mode on, enabling the monitor-side high-refresh mode such as WFHD/FHD 330 Hz. |
| `lg-dual-mode-off.bat` | Auto-detects the LG display, turns LG Dual Mode off, then asks Windows to restore `5120x2160 @ 165Hz`. |
| `lg-mode-game.bat` | Friendly alias for `lg-dual-mode-on.bat`. |
| `lg-mode-1080p-24-5.bat` | Applies the captured 24.5-inch 1080p preset (`VCP 0xF4 = 7`), enables Dual Mode, then asks Windows for `1920x1080 @ 330Hz`. |
| `lg-mode-5k2k-165.bat` | Friendly alias for `lg-dual-mode-off.bat`. |
| `lg-list-ddc-monitors.bat` | Lists DDC/CI physical monitor targets detected by Windows, such as `\\.\DISPLAY2\Monitor0`. |

## Input Switching Wrappers

| File | Description |
| --- | --- |
| `lg-input.bat` | Generic wrapper for `Set-LG45GX950AInput.ps1`. Example: `lg-input.bat -Target usbc -WhatIf`. |
| `lg-to-hdmi1.bat` | Switches the LG monitor input to HDMI 1. |
| `lg-to-hdmi2.bat` | Switches the LG monitor input to HDMI 2. |
| `lg-to-dp.bat` | Switches the LG monitor input to DisplayPort. |
| `lg-to-usbc.bat` | Switches the LG monitor input to USB-C. |
| `lg-windows-external-hdmi1.bat` | Runs `DisplaySwitch.exe /external`, then switches the LG monitor to HDMI 1. Useful for moving Windows to the external LG display and selecting the matching input. |

## Reference Folder

| Path | Description |
| --- | --- |
| `winddc-master/` | Local source reference for the `winddc` project that showed how LG's alternate input switching works. It is not required by the active wrapper scripts. |

## Useful Dry Checks

```bat
lg-dual-mode.bat -Mode on -WhatIf
lg-dual-mode.bat -Mode off -WhatIf
lg-input.bat -Target dp -WhatIf
lg-detect-display.bat
lg-list-ddc-monitors.bat
```
