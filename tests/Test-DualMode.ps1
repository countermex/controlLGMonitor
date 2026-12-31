$ErrorActionPreference = 'Stop'
$folder = Join-Path $PSScriptRoot '..\dual-mode'

# The fake display keeps these dry runs independent of the connected monitors.
function Test-Preset {
    param([string]$File, [string]$Command, [string]$Timing, [string[]]$Options)

    $launcher = Join-Path $folder $File
    $output = & $launcher @Options -Display DISPLAY999 -WhatIf
    if ($LASTEXITCODE -ne 0) { throw "$File $Options failed: $output" }

    $expected = @(
        "Would set \\.\DISPLAY999\Monitor0 VCP 0xB1 to $Command"
        if ($Timing -eq '5120x2160 @165Hz') { 'Would enable Windows Extend' }
        "Would set \\.\DISPLAY999 to $Timing"
    )
    if (($output -join '|') -ne ($expected -join '|')) {
        throw "Unexpected commands for $File $Options : $output"
    }
    "PASS $File $Options"
}

Test-Preset '24.5-inch 16x9 330Hz.bat' '8455 (0x2107)' '1920x1080 @330Hz'
Test-Preset '27-inch 16x9 330Hz.bat' '8452 (0x2104)' '1920x1080 @330Hz'
Test-Preset '34-inch 21x9 330Hz.bat' '8450 (0x2102)' '2560x1080 @330Hz'
Test-Preset '37-inch 16x9 330Hz.bat' '8454 (0x2106)' '1920x1080 @330Hz'
Test-Preset '39-inch 21x9 330Hz.bat' '8448 (0x2100)' '2560x1080 @330Hz'
Test-Preset '39-inch 21x9 165Hz.bat' '8704 (0x2200)' '5120x2160 @165Hz'
foreach ($mode in 'on', 'game', 'off', 'normal', 'native') {
    $options = @('-Mode', $mode, '-ApplyTiming')
    if ($mode -in 'on', 'game') {
        Test-Preset 'lg-dual-mode.bat' '8455 (0x2107)' '1920x1080 @330Hz' $options
    } else {
        Test-Preset 'lg-dual-mode.bat' '8704 (0x2200)' '5120x2160 @165Hz' $options
    }
}
