# LG 45GX950A Control Scripts

Switch between **24.5-inch 16:9 gaming at 330 Hz** and **full-screen 5K2K at 165 Hz**, or select a monitor input from Windows. The same shortcuts support [NVIDIA](#nvidia) and [AMD](#amd).

Use 64-bit Windows PowerShell with the graphics driver installed. Enable DDC/CI on the LG and make sure Windows has it active. Keep the folders together. If you have desktop shortcuts or hotkeys pointing to the old root-level files, update their paths.

| Folder | Contents |
| --- | --- |
| [dual-mode](dual-mode/) | Gaming and native-resolution presets |
| [inputs](inputs/) | HDMI, DisplayPort and USB-C switching |
| [diagnostics](diagnostics/) | Read-only display and DDC checks |
| [scripts](scripts/) | Shared PowerShell commands and C# driver bridge |
| [tests](tests/) | Offline Dual Mode regression checks |

## Quick start

Run these commands from the repository root in Command Prompt. They do not change the display.

```bat
diagnostics\lg-detect-display.bat
"dual-mode\24.5-inch 16x9 330Hz.bat" -WhatIf
"dual-mode\37-inch 16x9 165Hz.bat" -WhatIf
"dual-mode\39-inch 21x9 165Hz.bat" -WhatIf
inputs\lg-input.bat -Probe
inputs\lg-input.bat -Target dp -WhatIf
```

Check the selected monitor and GPU. Detection uses the LG identifiers `GSM7862`, `GSM7869`, `GSM786C` and `GSM786F`, then falls back to characteristic display modes on LG monitors. If multiple candidates match, specify the current display, for example `-Display DISPLAY2`. Windows can renumber displays after a mode change, so prefer automatic detection.

## Dual Mode

Double-click a shortcut in [dual-mode](dual-mode/) to apply it. Both GPU families use Windows DDC/CI through DXVA2, followed by a Windows display mode change.

| Shortcut | Picture | Windows timing | VCP 0xB1 |
| --- | --- | --- | --- |
| `24.5-inch 16x9 330Hz.bat` | Centered 16:9 | 1920x1080 at 330 Hz | `8455 (0x2107)` |
| `27-inch 16x9 330Hz.bat` | Centered 16:9 | 1920x1080 at 330 Hz | `8452 (0x2104)` |
| `34-inch 21x9 330Hz.bat` | Ultrawide | 2560x1080 at 330 Hz | `8450 (0x2102)` |
| `37-inch 16x9 330Hz.bat` | Full height, side bars | 1920x1080 at 330 Hz | `8454 (0x2106)` |
| `37-inch 16x9 165Hz.bat` | Off 16:9, Windows Extend | 3840x2160 at 165 Hz | `8705 (0x2201)` |
| `39-inch 21x9 330Hz.bat` | Full Wide | 2560x1080 at 330 Hz | `8448 (0x2100)` |
| `39-inch 21x9 165Hz.bat` | Full Wide, Windows Extend | 5120x2160 at 165 Hz | `8704 (0x2200)` |

The two **39-inch** labels refer to the same standard Full Wide area on this setup, not an additional cropped size. The **37-inch** label denotes full-height 16:9. These are shortcut labels, not measurements of the panel.

Add `-WhatIf` to preview a shortcut without changing the display. For direct PowerShell use, the seven `-Mode` values are `24.5inch`, `27inch`, `34inch`, `37inch` (330 Hz), `37inch-165`, `39inch-330` and `39inch-165`. Add `-ApplyTiming` to change the Windows resolution and refresh rate as well as the monitor preset.

The 24.5-inch size is part of the `0xB1` value. Do not send a separate `0xF4 = 7` command for this preset. [Set-LG45GX950ADualMode.ps1](scripts/Set-LG45GX950ADualMode.ps1) defines all presets.

### Size verification

The table combines Windows timing checks with visual checks on this LG. Windows reports the same resolution for several sizes, so the timing alone cannot identify the visible area.

On the RX 9070 XT, the Off 16:9 shortcut switched from 1920x1080 at 330 Hz to 3840x2160 at 165 Hz. The LG reported `GSM786F`, matching the manually selected Off 16:9 preset. Full Wide at 5K2K reports `GSM7862` instead.

| Tested code | Observation on this monitor |
| --- | --- |
| `0x2101` | 2560x1080 at 330 Hz. The menu label disagreed with the picture, which looked the same width as Full Wide. |
| `0x2103` | 1920x1080 at 330 Hz, full height without a size label. |
| `0x2105` | 1920x1080 at 330 Hz, smaller window without a size label. |
| `0x2206` | Full width, not Off 16:9. Use `0x2201` for the monitor's 16:9 Off mode (`GSM786F`), then request 3840x2160 at 165 Hz. |

## Input switching

Use `inputs\lg-input.bat -Target dp` for a real input request without changing the Windows layout. Use a connected source and keep the monitor joystick available. Switching away may disconnect the LG from Windows, in which case you must select the PC input manually to regain control.

| Shortcut in [inputs](inputs/) | Target | LG value | Windows layout |
| --- | --- | --- | --- |
| `lg-to-hdmi1.bat` | `hdmi1` | `0x90` | Unchanged |
| `lg-to-hdmi2.bat` | `hdmi2` | `0x91` | Unchanged |
| `lg-to-dp.bat` or `MonitorOn.bat` | `dp` | `0xD0` | Extend first |
| `lg-to-usbc.bat` or `MonitorOff.bat` | `usbc` or `usb-c` | `0xD1` | External only after driver success |
| `lg-windows-external-hdmi1.bat` | `hdmi1` | `0x90` | External only first |

Only the generic **input** launcher supports `-WhatIf`. Dedicated input shortcuts make real changes. The driver accepts the LG packet at destination `0x6E` with source `0x50` and VCP `0xF4`. For DisplayPort the full request is `6E 50 84 03 F4 00 D0 9D`. The current-input probe reads standard VCP `0x60`, which uses different values.

## NVIDIA

The NVIDIA driver supplies NvAPI (`nvapi64.dll`). The script maps the Windows display to the GPU output and uses `NvAPI_I2CWrite` for the alternate LG command. The probe reads through Windows DDC/CI, not NvAPI. The NVIDIA bridge compiles, but has not been retested on NVIDIA hardware since the driver paths were combined.

## AMD

The Radeon driver supplies ADL (`atiadlxx.dll`); no SDK installation is required. [LgDisplay.cs](scripts/LgDisplay.cs) matches the Windows display name to one AMD adapter and one connected, mapped logical display. [ADL DDC block access](https://gpuopen-librariesandsdks.github.io/adl/group__I2CDDCEDIDAPI.html) accepts the complete packet without guessing an I2C bus number. The probe prints the ADL adapter and logical display numbers, which may differ from the Windows display number.

**Verified on an RX 9070 XT over DisplayPort:** Two live round trips reached 1920x1080 at 330 Hz and restored 5120x2160 at 165 Hz. The centered 24.5-inch picture was visually confirmed. The AMD probe read DisplayPort (`0x000F`) from the LG. Switching to another input was not tested; a successful driver call alone does not confirm the monitor changed inputs.

## Diagnostics and tests

- `diagnostics\lg-detect-display.bat` lists active displays, hardware IDs, GPU names, current timings and the selected LG.
- `diagnostics\lg-list-ddc-monitors.bat` lists Windows physical monitor names.
- `diagnostics\lg-capture-dual-mode-state.bat` prints the current timing and VCP `0xB1`. On the tested AMD setup the readback was zero in **both** modes. Check the Windows timing and visible picture instead of treating zero as an Off command.
- `diagnostics\lg-capture-input-state.bat` reads VCP `0x60` through Windows.
- If Windows cannot find the LG, select the PC input, enable Extend and run detection again.

Run the shortcut checks without a connected LG:

```bat
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Test-DualMode.ps1
```
