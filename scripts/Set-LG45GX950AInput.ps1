param(
    [ValidateSet("hdmi1", "hdmi2", "dp", "usbc", "usb-c")]
    [string]$Target,

    [string]$Display = "Auto",

    [byte]$SourceAddress = 0x50,

    [switch]$ListCodes,
    [switch]$Probe,
    [switch]$WhatIf,
    [switch]$CompileOnly
)

$ErrorActionPreference = "Stop"

$inputCodes = @{
    "hdmi1" = 0x90
    "hdmi2" = 0x91
    "dp"    = 0xD0
    "usbc"  = 0xD1
    "usb-c" = 0xD1
}

if ($ListCodes) {
    "LG 45GX950A alternate input values:"
    "  hdmi1 = 0x90 / 144"
    "  hdmi2 = 0x91 / 145"
    "  dp    = 0xD0 / 208"
    "  usbc  = 0xD1 / 209"
    exit 0
}

if ($Probe -and ($Target -or $CompileOnly -or $WhatIf)) {
    throw "Use -Probe alone or with -Display."
}
if (-not ($Target -or $CompileOnly -or $Probe)) {
    throw "Missing -Target. Use one of: hdmi1, hdmi2, dp, usbc."
}

$bridge = Join-Path $PSScriptRoot "Set-LG45GX950AAltVcp.ps1"
if ($Probe) {
    & $bridge -Display $Display -Probe
} elseif ($CompileOnly) {
    & $bridge -CompileOnly
} else {
    $value = [byte]$inputCodes[$Target]
    "Input request: {0} (0x{1:X2})" -f $Target, $value
    & $bridge -Display $Display -VcpCode 0xF4 -Value $value -SourceAddress $SourceAddress -WhatIf:$WhatIf
}
