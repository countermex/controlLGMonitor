param(
    [switch]$PhysicalMonitor,
    [switch]$ListCandidates
)

$ErrorActionPreference = "Stop"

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

function Get-CandidateScore {
    param(
        [uint32]$CurrentWidth,
        [uint32]$CurrentHeight,
        [uint32]$CurrentFrequency,
        [object[]]$Modes
    )

    $score = 0

    if ($CurrentWidth -eq 5120 -and $CurrentHeight -eq 2160) {
        $score += 5000
    }
    if ($CurrentWidth -eq 1920 -and $CurrentHeight -eq 1080 -and $CurrentFrequency -ge 240) {
        $score += 4000
    }

    foreach ($mode in $Modes) {
        if ($mode.Width -eq 5120 -and $mode.Height -eq 2160) {
            $score += 10000
        }
        if ($mode.Width -eq 1920 -and $mode.Height -eq 1080 -and $mode.Frequency -ge 240) {
            $score += 8000
        }
        if ($mode.Width -eq 5120 -and $mode.Height -eq 2160 -and $mode.Frequency -ge 100) {
            $score += 2000
        }
        if ($mode.Width -eq 1920 -and $mode.Height -eq 1080 -and $mode.Frequency -ge 330) {
            $score += 3000
        }
    }

    return $score
}

$candidates = @()

for ($index = 1; $index -le 16; $index++) {
    $display = "\\.\DISPLAY$index"
    $current = New-Object LgDisplayResolver.Native+DisplayMode
    if (-not [LgDisplayResolver.Native]::TryCurrent($display, [ref]$current)) {
        continue
    }

    $modes = [LgDisplayResolver.Native]::ListModes($display)
    $score = Get-CandidateScore -CurrentWidth $current.Width -CurrentHeight $current.Height -CurrentFrequency $current.Frequency -Modes $modes

    $candidates += [pscustomobject]@{
        Display = $display
        PhysicalMonitor = "$display\Monitor0"
        Current = "{0}x{1} @{2}Hz" -f $current.Width, $current.Height, $current.Frequency
        Score = $score
    }
}

if ($ListCandidates) {
    $candidates |
        Sort-Object Score -Descending |
        ForEach-Object {
            "{0} ({1}) score={2}" -f $_.Display, $_.Current, $_.Score
        }
    exit 0
}

$best = $candidates | Sort-Object Score -Descending | Select-Object -First 1
if (-not $best -or $best.Score -le 0) {
    throw "Could not auto-detect the LG 45GX950A display. Run Resolve-LG45GX950ADisplay.ps1 -ListCandidates and pass -Display manually."
}

if ($PhysicalMonitor) {
    $best.PhysicalMonitor
} else {
    $best.Display
}
