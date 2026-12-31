# AMD Migration Paths for LG 45GX950A Control Scripts

## RX 9070 XT migration

Implemented in `LgDisplay.cs`, `Set-LG45GX950AAltVcp.ps1` and
`Set-LG45GX950AInput.ps1`. Run the existing batch files with 64-bit Windows
PowerShell. No SDK installation or separate helper executable is needed.

- Dual Mode still uses Windows DXVA2. Resolution changes still use Windows display settings.
- Alternate VCP commands use the GPU attached to the selected Windows display.
  AMD uses ADL2 from the installed driver; NVIDIA uses NvAPI.
- The resolver looks for the UltraGear hardware IDs recorded on this PC:
  `GSM7862`, `GSM7869`, `GSM786C`. It falls back to characteristic modes on
  LG (GSM) monitors only. Multiple candidates require an explicit display.
- ADL matches the Windows display name to an adapter, then checks the logical
  adapter index and connected/mapped flags. It refuses ambiguous mappings.
  Do not hard-code Windows display numbers, adapter indices or I2C lines.

We chose [ADL DDC block access](https://gpuopen-librariesandsdks.github.io/adl/group__I2CDDCEDIDAPI.html)
because it targets a logical display and accepts a complete command including
both addresses, as in [AMD's example](https://github.com/GPUOpen-LibrariesAndSDKs/display-library/blob/master/Sample/DDCBlockAccess/DDCBlockAccessDlg.cpp).
ADLX raw I2C is an alternative for future drivers, not a runtime dependency.

## Verification

On this RX 9070 XT, `atiadlxx.dll` version 7.25.10.1590 returned a valid
checksummed VCP 0x60 reply (0x0011) from the Samsung LS27D80xU. It was
Windows DISPLAY7, ADL adapter 5, logical display 12 at test time. The LG was
disconnected. Automatic LG selection and explicit alternate writes (dry run)
refused the Samsung. Simulated tests checked all four input frames, the USB-C
alias, 0xF4=7, and both Dual Mode dry runs. No monitor settings were changed.

With the LG active on the PC, DDC/CI enabled and Windows in Extend mode:

```bat
lg-detect-display.bat
lg-input.bat -Probe
lg-input.bat -Target dp -WhatIf
lg-dual-mode.bat -Mode on -WhatIf
lg-dual-mode.bat -Mode off -WhatIf
```

Check for the LG ID and expected GPU. `-Probe` requests the current input
(standard VCP 0x60); it does not switch inputs. An explicit `-Display DISPLAYn`
can probe a different monitor. `-WhatIf` checks the mapping without a DDC write.
For DP expect `6E 50 84 03 F4 00 D0 9D`.

Still unverified: the LG accepting alternate-address writes on AMD, switching
back from another source, Dual Mode, and the 24.5-inch preset. Test with
a live destination and the monitor joystick available for recovery.
Use `lg-input.bat -Target dp` for a real DP request without a Windows layout
change. A successful driver return means the packet was sent, not that the
monitor acted on it. If the LG disappears from Windows after switching away,
restore the PC input manually before retrying.

## LG packet

- DDC/CI destination address: `0x6E`
- Alternate source/register address: `0x50`
- VCP code: `0xF4`
- Payload following those two addresses:

```text
84 03 F4 00 <input-value> <checksum>
```

Known input values:

| Target | Value |
| --- | --- |
| HDMI 1 | `0x90` / `144` |
| HDMI 2 | `0x91` / `145` |
| DisplayPort | `0xD0` / `208` |
| USB-C | `0xD1` / `209` |

## Future paths

- [ADLX I2C Write](https://gpuopen.com/manuals/adlx/adlx-sdk-references/adlx-interfaces/i2c/iadlxi2c/write/):
  obtain IADLXI2C through IADLXSystem::GetI2C and check IsSupported. A safe
  GPU/display-to-line mapping is required before testing writes. Do not scan
  buses with write commands.
- [ADL SDK](https://github.com/GPUOpen-LibrariesAndSDKs/display-library):
  ADL2_Display_WriteAndReadI2C is a lower-level alternative with the same
  mapping problem. Prefer the implemented ADL2_Display_DDCBlockAccess_Get
  while supported.
- Standard Windows SetVCPFeature cannot select the custom source address.
  A VCP 0x60 read does not prove a standard input write will work.
