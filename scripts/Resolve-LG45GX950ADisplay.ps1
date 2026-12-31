param(
    [switch]$PhysicalMonitor,
    [switch]$ListCandidates
)

$ErrorActionPreference = "Stop"

if (-not ("LgDdcAlt.Screen" -as [type])) {
    Add-Type -Path (Join-Path $PSScriptRoot "LgDisplay.cs")
}

if (-not ("LgDisplayResolver.Native" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace LgDisplayResolver
{
    public static class Native
    {
        private const int ENUM_CURRENT_SETTINGS = -1;

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        public struct DEVMODE
        {
            private const int CCHDEVICENAME = 32;
            private const int CCHFORMNAME = 32;

            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCHDEVICENAME)]
            public string dmDeviceName;
            public ushort dmSpecVersion;
            public ushort dmDriverVersion;
            public ushort dmSize;
            public ushort dmDriverExtra;
            public uint dmFields;
            public int dmPositionX;
            public int dmPositionY;
            public uint dmDisplayOrientation;
            public uint dmDisplayFixedOutput;
            public short dmColor;
            public short dmDuplex;
            public short dmYResolution;
            public short dmTTOption;
            public short dmCollate;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCHFORMNAME)]
            public string dmFormName;
            public ushort dmLogPixels;
            public uint dmBitsPerPel;
            public uint dmPelsWidth;
            public uint dmPelsHeight;
            public uint dmDisplayFlags;
            public uint dmDisplayFrequency;
            public uint dmICMMethod;
            public uint dmICMIntent;
            public uint dmMediaType;
            public uint dmDitherType;
            public uint dmReserved1;
            public uint dmReserved2;
            public uint dmPanningWidth;
            public uint dmPanningHeight;
        }

        public struct DisplayMode
        {
            public uint Width;
            public uint Height;
            public uint Frequency;
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern bool EnumDisplaySettings(string lpszDeviceName, int iModeNum, ref DEVMODE lpDevMode);

        private static DEVMODE EmptyDevMode()
        {
            DEVMODE mode = new DEVMODE();
            mode.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
            return mode;
        }

        public static bool TryCurrent(string displayName, out DisplayMode result)
        {
            DEVMODE mode = EmptyDevMode();
            if (!EnumDisplaySettings(displayName, ENUM_CURRENT_SETTINGS, ref mode))
            {
                result = new DisplayMode();
                return false;
            }

            result = new DisplayMode {
                Width = mode.dmPelsWidth,
                Height = mode.dmPelsHeight,
                Frequency = mode.dmDisplayFrequency
            };
            return true;
        }

        public static DisplayMode[] ListModes(string displayName)
        {
            List<DisplayMode> modes = new List<DisplayMode>();
            for (int index = 0; ; index++)
            {
                DEVMODE mode = EmptyDevMode();
                if (!EnumDisplaySettings(displayName, index, ref mode))
                {
                    break;
                }

                modes.Add(new DisplayMode {
                    Width = mode.dmPelsWidth,
                    Height = mode.dmPelsHeight,
                    Frequency = mode.dmDisplayFrequency
                });
            }
            return modes.ToArray();
        }
    }
}
"@
}

function Test-LGMode {
    param($Mode)

    return (($Mode.Width -eq 5120 -and $Mode.Height -eq 2160) -or
            ($Mode.Width -eq 1920 -and $Mode.Height -eq 1080 -and $Mode.Frequency -ge 240))
}

$candidates = @()

foreach ($screen in [LgDdcAlt.Screen]::Active()) {
    $display = $screen.Name
    $current = New-Object LgDisplayResolver.Native+DisplayMode
    if (-not [LgDisplayResolver.Native]::TryCurrent($display, [ref]$current)) {
        continue
    }

    $modeMatch = $false
    if (-not $screen.KnownLg -and $screen.Monitor -like 'GSM*') {
        $modeMatch = Test-LGMode $current
        foreach ($mode in [LgDisplayResolver.Native]::ListModes($display)) {
            if (Test-LGMode $mode) {
                $modeMatch = $true
                break
            }
        }
    }

    $candidates += [pscustomobject]@{
        Display = $display
        Monitor = $screen.Monitor
        Gpu = $screen.Gpu
        KnownLg = $screen.KnownLg
        PhysicalMonitor = "$display\Monitor0"
        Current = "{0}x{1} @{2}Hz" -f $current.Width, $current.Height, $current.Frequency
        ModeMatch = $modeMatch
    }
}

$matchesById = @($candidates | Where-Object KnownLg)
$targets = $matchesById
if (-not $targets.Count) {
    $targets = @($candidates | Where-Object ModeMatch)
}

if ($ListCandidates) {
    foreach ($candidate in $candidates) {
        "{0} ({1}) {2} on {3}" -f $candidate.Display, $candidate.Current, $candidate.Monitor, $candidate.Gpu
    }
    if ($targets.Count -eq 1) { "LG target: " + $targets[0].Display }
    elseif ($targets.Count -eq 0) { "LG not active or not recognized." }
    else { "Multiple LG candidates. Specify -Display DISPLAYn." }
    return
}

if (-not $targets.Count) {
    throw "LG not active or not recognized. Connect the LG to the PC, enable Extend, then run diagnostics\lg-detect-display.bat."
}
if ($targets.Count -gt 1) { throw "Multiple LG candidates. Specify -Display DISPLAYn." }
$best = $targets[0]
[void][LgDdcAlt.Screen]::Find($best.Display)
if ($PhysicalMonitor) {
    $best.PhysicalMonitor
} else {
    $best.Display
}
