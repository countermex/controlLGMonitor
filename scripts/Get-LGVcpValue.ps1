param(
    [byte]$VcpCode,

    [string]$Display = "Auto",

    [switch]$WhatIf,
    [switch]$CompileOnly
)

$ErrorActionPreference = "Stop"

if ((-not $CompileOnly) -and (-not $PSBoundParameters.ContainsKey('VcpCode'))) {
    throw "Missing -VcpCode. Example: -VcpCode 0xB1."
}

function Resolve-LGDisplay {
    param([string]$Name)

    if ($Name -and $Name -ne "Auto") {
        return $Name
    }

    $resolver = Join-Path $PSScriptRoot "Resolve-LG45GX950ADisplay.ps1"
    & $resolver -PhysicalMonitor
}

function Get-DisplayParts {
    param([string]$Name)

    $base = $Name
    $index = 0

    if ($Name -match '^(\\\\\.\\DISPLAY\d+)\\Monitor(\d+)$') {
        $base = $Matches[1]
        $index = [int]$Matches[2]
    } elseif ($Name -match '^(\\\\\.\\DISPLAY\d+)$') {
        $base = $Matches[1]
    } elseif ($Name -match '^(DISPLAY\d+)$') {
        $base = "\\.\$Name"
    }

    [pscustomobject]@{
        Base = $base
        MonitorIndex = $index
    }
}

if (-not ("LgVcpReader.Ddc" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace LgVcpReader
{
    public static class Ddc
    {
        private delegate bool MonitorEnumProc(IntPtr hMonitor, IntPtr hdcMonitor, IntPtr lprcMonitor, IntPtr dwData);

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct MONITORINFOEX
        {
            public int cbSize;
            public int rcMonitorLeft, rcMonitorTop, rcMonitorRight, rcMonitorBottom;
            public int rcWorkLeft, rcWorkTop, rcWorkRight, rcWorkBottom;
            public int dwFlags;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
            public string szDevice;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct PHYSICAL_MONITOR
        {
            public IntPtr hPhysicalMonitor;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
            public string szPhysicalMonitorDescription;
        }

        [DllImport("user32.dll")]
        private static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr lprcClip, MonitorEnumProc lpfnEnum, IntPtr dwData);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern bool GetMonitorInfo(IntPtr hMonitor, ref MONITORINFOEX lpmi);

        [DllImport("dxva2.dll")]
        private static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, out uint pdwNumberOfPhysicalMonitors);

        [DllImport("dxva2.dll", CharSet = CharSet.Unicode)]
        private static extern bool GetPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, uint dwPhysicalMonitorArraySize, [Out] PHYSICAL_MONITOR[] pPhysicalMonitorArray);

        [DllImport("dxva2.dll")]
        private static extern bool DestroyPhysicalMonitor(IntPtr hMonitor);

        [DllImport("dxva2.dll")]
        private static extern bool GetVCPFeatureAndVCPFeatureReply(IntPtr hMonitor, byte bVCPCode, IntPtr pvct, out uint pdwCurrentValue, out uint pdwMaximumValue);

        private static List<Tuple<string, PHYSICAL_MONITOR>> OpenPhysicalMonitors()
        {
            List<Tuple<string, PHYSICAL_MONITOR>> monitors = new List<Tuple<string, PHYSICAL_MONITOR>>();
            EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, delegate (IntPtr hMonitor, IntPtr hdcMonitor, IntPtr lprcMonitor, IntPtr dwData)
            {
                MONITORINFOEX info = new MONITORINFOEX();
                info.cbSize = Marshal.SizeOf(typeof(MONITORINFOEX));
                string deviceName = "";
                if (GetMonitorInfo(hMonitor, ref info)) deviceName = info.szDevice;

                uint count;
                if (!GetNumberOfPhysicalMonitorsFromHMONITOR(hMonitor, out count) || count == 0) return true;

                PHYSICAL_MONITOR[] physicals = new PHYSICAL_MONITOR[count];
                if (!GetPhysicalMonitorsFromHMONITOR(hMonitor, count, physicals)) return true;

                foreach (PHYSICAL_MONITOR physical in physicals)
                {
                    monitors.Add(Tuple.Create(deviceName, physical));
                }
                return true;
            }, IntPtr.Zero);

            return monitors;
        }

        public struct VcpReading
        {
            public uint CurrentValue;
            public uint MaximumValue;
        }

        public static VcpReading GetValue(string displayName, int monitorIndex, byte vcpCode)
        {
            List<Tuple<string, PHYSICAL_MONITOR>> opened = OpenPhysicalMonitors();
            Dictionary<string, int> indexes = new Dictionary<string, int>();
            try
            {
                foreach (Tuple<string, PHYSICAL_MONITOR> item in opened)
                {
                    int index = 0;
                    if (indexes.ContainsKey(item.Item1))
                    {
                        index = indexes[item.Item1] + 1;
                    }
                    indexes[item.Item1] = index;

                    if (String.Equals(item.Item1, displayName, StringComparison.OrdinalIgnoreCase) && index == monitorIndex)
                    {
                        uint current, maximum;
                        if (!GetVCPFeatureAndVCPFeatureReply(item.Item2.hPhysicalMonitor, vcpCode, IntPtr.Zero, out current, out maximum))
                        {
                            throw new InvalidOperationException(
                                "GetVCPFeature failed for " + displayName + "\\Monitor" + monitorIndex +
                                " VCP 0x" + vcpCode.ToString("X2") + ".");
                        }
                        return new VcpReading { CurrentValue = current, MaximumValue = maximum };
                    }
                }
                throw new InvalidOperationException("Monitor not found: " + displayName + "\\Monitor" + monitorIndex + ".");
            }
            finally
            {
                foreach (Tuple<string, PHYSICAL_MONITOR> item in opened)
                {
                    DestroyPhysicalMonitor(item.Item2.hPhysicalMonitor);
                }
            }
        }
    }
}
"@
}

if ($CompileOnly) {
    "Compiled VCP reader bridge."
    exit 0
}

$Display = Resolve-LGDisplay $Display
$parts = Get-DisplayParts $Display

if ($WhatIf) {
    "Would read {0}\Monitor{1} VCP 0x{2:X2}" -f $parts.Base, $parts.MonitorIndex, $VcpCode
    exit 0
}

$reading = [LgVcpReader.Ddc]::GetValue($parts.Base, $parts.MonitorIndex, $VcpCode)
"{0}\Monitor{1} VCP 0x{2:X2} = {3} (0x{3:X4}), max {4}" -f $parts.Base, $parts.MonitorIndex, $VcpCode, $reading.CurrentValue, $reading.MaximumValue
