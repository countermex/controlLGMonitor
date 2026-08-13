param(
    [string]$Display = "Auto",

    [uint32]$Width,
    [uint32]$Height,
    [uint32]$Frequency,

    [switch]$ListModes,
    [switch]$WhatIf,
    [switch]$CompileOnly
)

$ErrorActionPreference = "Stop"

function Resolve-LGDisplay {
    param([string]$Name)

    if ($Name -and $Name -ne "Auto") {
        return $Name
    }

    $resolver = Join-Path $PSScriptRoot "Resolve-LG45GX950ADisplay.ps1"
    & $resolver
}

if (-not ("LgDisplayMode.Native" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace LgDisplayMode
{
    public static class Native
    {
        private const int ENUM_CURRENT_SETTINGS = -1;
        private const int ENUM_REGISTRY_SETTINGS = -2;
        private const int DISP_CHANGE_SUCCESSFUL = 0;
        private const int DM_BITSPERPEL = 0x00040000;
        private const int DM_PELSWIDTH = 0x00080000;
        private const int DM_PELSHEIGHT = 0x00100000;
        private const int DM_DISPLAYFREQUENCY = 0x00400000;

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
            public uint BitsPerPel;
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern bool EnumDisplaySettings(string lpszDeviceName, int iModeNum, ref DEVMODE lpDevMode);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int ChangeDisplaySettingsEx(string lpszDeviceName, ref DEVMODE lpDevMode, IntPtr hwnd, uint dwflags, IntPtr lParam);

        private static DEVMODE EmptyDevMode()
        {
            DEVMODE mode = new DEVMODE();
            mode.dmSize = (ushort)Marshal.SizeOf(typeof(DEVMODE));
            return mode;
        }

        public static DisplayMode Current(string displayName)
        {
            DEVMODE mode = EmptyDevMode();
            if (!EnumDisplaySettings(displayName, ENUM_CURRENT_SETTINGS, ref mode))
            {
                throw new InvalidOperationException("EnumDisplaySettings current failed for " + displayName + ".");
            }

            return new DisplayMode {
                Width = mode.dmPelsWidth,
                Height = mode.dmPelsHeight,
                Frequency = mode.dmDisplayFrequency,
                BitsPerPel = mode.dmBitsPerPel
            };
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
                    Frequency = mode.dmDisplayFrequency,
                    BitsPerPel = mode.dmBitsPerPel
                });
            }
            return modes.ToArray();
        }

        public static void SetMode(string displayName, uint width, uint height, uint frequency)
        {
            DEVMODE mode = EmptyDevMode();
            if (!EnumDisplaySettings(displayName, ENUM_CURRENT_SETTINGS, ref mode))
            {
                mode = EmptyDevMode();
                if (!EnumDisplaySettings(displayName, ENUM_REGISTRY_SETTINGS, ref mode))
                {
                    throw new InvalidOperationException("EnumDisplaySettings failed for " + displayName + ".");
                }
            }

            mode.dmPelsWidth = width;
            mode.dmPelsHeight = height;
            mode.dmFields = DM_PELSWIDTH | DM_PELSHEIGHT;

            if (frequency > 0)
            {
                mode.dmDisplayFrequency = frequency;
                mode.dmFields |= DM_DISPLAYFREQUENCY;
            }

            if (mode.dmBitsPerPel > 0)
            {
                mode.dmFields |= DM_BITSPERPEL;
            }

            int result = ChangeDisplaySettingsEx(displayName, ref mode, IntPtr.Zero, 0, IntPtr.Zero);
            if (result != DISP_CHANGE_SUCCESSFUL)
            {
                throw new InvalidOperationException("ChangeDisplaySettingsEx failed for " + displayName + " with result " + result + ".");
            }
        }
    }
}
"@
}

if ($CompileOnly) {
    "Compiled Windows display mode bridge."
    exit 0
}

$Display = Resolve-LGDisplay $Display

if ($ListModes) {
    [LgDisplayMode.Native]::ListModes($Display) |
        Sort-Object Width, Height, Frequency, BitsPerPel -Unique |
        ForEach-Object {
            "{0}x{1} @{2}Hz {3}bpp" -f $_.Width, $_.Height, $_.Frequency, $_.BitsPerPel
        }
    exit 0
}

if (-not $Width -or -not $Height) {
    $current = [LgDisplayMode.Native]::Current($Display)
    "Current {0}: {1}x{2} @{3}Hz {4}bpp" -f $Display, $current.Width, $current.Height, $current.Frequency, $current.BitsPerPel
    exit 0
}

if ($WhatIf) {
    if ($Frequency) {
        "Would set {0} to {1}x{2} @{3}Hz" -f $Display, $Width, $Height, $Frequency
    } else {
        "Would set {0} to {1}x{2}" -f $Display, $Width, $Height
    }
    exit 0
}

[LgDisplayMode.Native]::SetMode($Display, $Width, $Height, $Frequency)

if ($Frequency) {
    "Set {0} to {1}x{2} @{3}Hz" -f $Display, $Width, $Height, $Frequency
} else {
    "Set {0} to {1}x{2}" -f $Display, $Width, $Height
}
