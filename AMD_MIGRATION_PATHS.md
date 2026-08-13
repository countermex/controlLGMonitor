# AMD Migration Paths for LG 45GX950A Control Scripts

## Current Compatibility

The existing monitor-control scripts are split into two implementation paths:

- Dual Mode switching uses the Windows DDC/CI API through `dxva2.dll` and `SetVCPFeature`.
  - Script: `Set-LG45GX950ADualMode.ps1`
  - Expected AMD compatibility: likely works, assuming Windows exposes the monitor as a DDC-capable physical monitor.

- Input switching uses NVIDIA NvAPI raw I2C access through `nvapi64.dll`.
  - Script: `Set-LG45GX950AInput.ps1`
  - Wrappers: `lg-to-hdmi1.bat`, `lg-to-hdmi2.bat`, `lg-to-dp.bat`, `lg-to-usbc.bat`, `lg-input.bat`
  - Expected AMD compatibility: does not work on an AMD-only system.

The input switching path is NVIDIA-specific because the LG 45GX950A uses an alternate input-switching command:

- DDC/CI destination address: `0x6E`
- Alternate source/register address: `0x50`
- VCP code: `0xF4`
- Payload format currently sent by NvAPI:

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

## AMD API Equivalents

AMD does have equivalents to NvAPI for driver/display control and raw I2C access.

### Preferred New Path: ADLX

AMD's current SDK is ADLX, AMD Device Library eXtra.

Relevant APIs:

- `IADLXI2C`
- `IADLXI2C::IsSupported`
- `IADLXI2C::Write`
- `IADLXSystem::GetI2C`

ADLX `Write` takes:

- I2C line
- speed in KHz
- shifted 7-bit I2C slave address
- offset
- data size
- data buffer

This appears to be the closest AMD equivalent to the current NvAPI raw I2C write.

Important docs:

- ADLX overview: https://gpuopen.com/adlx/
- ADLX I2C interface: https://gpuopen.com/manuals/adlx/adlx-sdk-references/adlx-interfaces/i2c/iadlxi2c/
- ADLX I2C Write: https://gpuopen.com/manuals/adlx/adlx-sdk-references/adlx-interfaces/i2c/iadlxi2c/write/
- ADLX GetI2C: https://gpuopen.com/manuals/adlx/adlx-_d_o_x__i_a_d_l_x_system__get_i2_c/
- ADLX compatibility: https://gpuopen.com/manuals/adlx/adlx-page_guide__compatibility/

Pros:

- AMD's recommended modern SDK.
- Forward/backward compatibility is a stated design goal.
- Native C and C++ support, with possible bindings for C#, Java, and Python.
- Has direct I2C write support.

Cons / unknowns:

- Requires mapping our auto-detected Windows display target, such as `\\.\DISPLAY1` or `\\.\DISPLAY2`, to an ADLX GPU/display/I2C line.
- Need to confirm which `ADLX_I2C_LINE` value reaches the monitor DDC bus for this LG display.
- Need to confirm whether ADLX permits writing the LG side-channel command using source/register address `0x50`.

### Legacy Path: ADL

AMD's older SDK is ADL, AMD Display Library. AMD now describes ADL as superseded by ADLX, but ADL remains relevant and has explicit I2C/DDC APIs.

Relevant APIs:

- `ADL2_Display_WriteAndReadI2C`
- `ADL_Display_WriteAndReadI2C`
- `ADL2_Display_DDCBlockAccess_Get`
- `ADL_Display_DDCBlockAccess_Get`

Important docs:

- ADL overview: https://gpuopen.com/archived/adl/
- ADL I2C/DDC APIs: https://gpuopen-librariesandsdks.github.io/adl/group__I2CDDCEDIDAPI.html
- ADL SDK repository: https://github.com/GPUOpen-LibrariesAndSDKs/display-library

Pros:

- Explicit display-index based I2C/DDC functions may map more naturally to the existing monitor utility.
- Existing documentation says ADL supports unmanaged C/C++ and managed C# applications.
- The current `winddc-master` notes already mention ADL as the AMD-side equivalent to investigate.

Cons / unknowns:

- Legacy API; AMD recommends ADLX for new work.
- Need to map the auto-detected Windows display name, such as `\\.\DISPLAY1` or `\\.\DISPLAY2`, to `iAdapterIndex` and `iDisplayIndex`.
- Need to test whether ADL allows the same LG alternate source/register address behavior that NvAPI currently provides.

## Recommended Migration Strategy

1. Keep the existing Dual Mode script unchanged.
   - It uses standard Windows DDC/CI and should be GPU-vendor independent.

2. Add a new AMD input-switching bridge rather than rewriting the existing NVIDIA one immediately.
   - Suggested script name: `Set-LG45GX950AInputAmd.ps1`
   - Suggested native helper name, if needed: `LgDdcAmdBridge.exe`

3. Prototype with ADLX first.
   - Initialize ADLX.
   - Enumerate AMD GPUs/displays.
   - Find a stable mapping from Windows display name or EDID to the ADLX GPU/display.
   - Get the I2C interface with `IADLXSystem::GetI2C`.
   - Check support with `IADLXI2C::IsSupported`.
   - Send the same LG payload currently used by NvAPI.

4. If ADLX cannot reach the monitor DDC bus or cannot send this form of command, try ADL.
   - Use `ADL2_Display_WriteAndReadI2C` or `ADL2_Display_DDCBlockAccess_Get`.
   - Compare the required address, offset/register, and payload fields against the current NvAPI packet.

5. Only after the AMD path is proven, add auto-detection.
   - NVIDIA detected: use current NvAPI path.
   - AMD detected: use ADLX/ADL path.
   - Unknown GPU: print a clear error and keep Dual Mode available.

## Test Plan After Installing AMD GPU

Run these first:

```bat
lg-list-ddc-monitors.bat
lg-dual-mode.bat -Mode on -WhatIf
lg-dual-mode.bat -Mode off -WhatIf
```

Then verify the actual Dual Mode commands:

```bat
lg-dual-mode-on.bat
lg-dual-mode-off.bat
```

For the new AMD input bridge, test non-destructively first:

```bat
lg-input.bat -Target dp -WhatIf
```

Then test one real input switch while another way back is available, such as the monitor OSD or another cable/input path.

## Open Questions

- Which AMD card/driver version will be used?
- Does the AMD driver expose the LG monitor's DDC bus through ADLX `IADLXI2C`?
- Which `ADLX_I2C_LINE` maps to the connected display's DDC channel?
- Does ADLX or ADL support the LG alternate source/register address `0x50` in the same way NvAPI does?
- Can the AMD implementation be embedded in PowerShell with `Add-Type`, or should it be a small native C/C++ helper?
