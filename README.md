# LG 45GX950A Control Scripts

Switch inputs, toggle Dual Mode, and change Windows display modes on the LG 45GX950A. The same shortcuts work with [NVIDIA](#nvidia) and [AMD](#amd) drivers. The scripts choose the GPU driving the LG each time you run them.

Keep the scripts and `LgDisplay.cs` together. Use 64-bit Windows PowerShell, enable DDC/CI on the LG, and make sure Windows has the monitor active. Run these checks from the project folder before switching inputs:

```bat
lg-detect-display.bat
lg-input.bat -Probe
lg-input.bat -Target dp -WhatIf
```

Check that the selected display is the LG and the GPU matches the cable connection. These commands do not change the input. If Windows renumbers the displays, run detection again.

## NVIDIA

Input switching uses **NvAPI** (`nvapi64.dll`) from the NVIDIA graphics driver. The script maps the Windows display to the NVIDIA GPU and output, then sends the LG command using `NvAPI_I2CWrite`.

The probe reads the current input through Windows DDC/CI. The dry run should say `NVIDIA NvAPI`. Neither check exercises an NVIDIA write. The updated bridge compiled but has not been retested on NVIDIA hardware since the AMD migration.

## AMD

Input switching uses **AMD Display Library (ADL)** (`atiadlxx.dll`) from the Radeon driver. No separate SDK is required. The script maps the Windows display to a connected AMD output instead of assuming a fixed GPU or bus number.

The probe should show `AMD ADL`, the adapter and display numbers, and a `VCP 0x60` input value. The dry run checks the AMD mapping without sending a switch command.

**RX 9070 XT status:** The driver returned a valid input reading from a Samsung monitor. The LG was disconnected, so actual LG switching and Dual Mode on AMD remain unverified. See [AMD migration notes](AMD_MIGRATION_PATHS.md) for test results and recovery steps.

## Shared Controls

Both GPUs use Windows DDC/CI for Dual Mode and Windows display settings for resolution changes. To request a real input switch without changing the Windows desktop layout, run `lg-input.bat -Target dp` with a live DisplayPort source. Other targets are `hdmi1`, `hdmi2`, and `usbc`. Keep the monitor joystick available in case Windows loses access after switching.

## Main PowerShell Scripts

| File | Description |
| --- | --- |
| `Set-LG45GX950ADualMode.ps1` | Sends standard DDC/CI VCP commands through Windows Dxva2. Used for LG Dual Mode: `VCP 0xB1 = 8448` turns Dual Mode on, and `VCP 0xB1 = 8704` returns to normal/native mode. Also supports `-ListMonitors`, `-WhatIf`, and raw `-VcpCode`/`-Value` testing. |
| `Set-LG45GX950AInput.ps1` | Switches LG inputs via AMD ADL or NVIDIA NvAPI. Supports `hdmi1`, `hdmi2`, `dp`, and `usbc`, plus `-ListCodes`, `-Probe`, `-WhatIf`, and `-CompileOnly`. |
| `Set-LG45GX950AAltVcp.ps1`, `LgDisplay.cs` | Shared alternate-address VCP bridge. Uses the driver of the GPU connected to the selected display. Keep both files beside the scripts. |
| `Set-WindowsDisplayMode.ps1` | Sets the Windows display mode for a target display using `ChangeDisplaySettingsEx`. Used by the 1080p 24.5-inch and 5K2K wrappers. |
| `Resolve-LG45GX950ADisplay.ps1` | Detects the LG by monitor hardware ID, with a display-mode fallback for other LG IDs. |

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
| `lg-to-dp.bat` | Enables Windows Extend, then requests DisplayPort. |
| `lg-to-usbc.bat` | Requests USB-C, then runs Windows external-only mode if the driver accepted the request. |
| `lg-windows-external-hdmi1.bat` | Runs `DisplaySwitch.exe /external`, then switches the LG monitor to HDMI 1. Useful for moving Windows to the external LG display and selecting the matching input. |

## Dual Mode Checks

Use the generic wrapper for dry runs. The dedicated shortcuts perform real changes.

```bat
lg-dual-mode.bat -Mode on -WhatIf
lg-dual-mode.bat -Mode off -WhatIf
lg-list-ddc-monitors.bat
```
