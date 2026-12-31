param(
    [ValidateSet("on", "off", "game", "normal", "native", "24.5inch", "27inch", "34inch", "full-height", "full-wide")]
    [string]$Mode,

    [string]$Display = "Auto",

    [byte]$VcpCode = 0xB1,
    [uint32]$Value,

    [switch]$ApplyTiming,
    [switch]$ListMonitors,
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

if ($ApplyTiming -and -not $Mode) {
    throw "Specify -Mode on or off with -ApplyTiming."
}
if ($Mode) {
    if ($PSBoundParameters.ContainsKey('VcpCode') -or $PSBoundParameters.ContainsKey('Value')) {
        throw "Use either -Mode or a raw VCP command, not both."
    }
    # These are observed LG commands, not sequential screen-size indices.
    $Value = switch ($Mode) {
        { $_ -in @("on", "game", "24.5inch") } { 0x2107 }
        "27inch"                             { 0x2104 }
        "full-height"                        { 0x2106 }
        "34inch"                             { 0x2102 }
        "full-wide"                          { 0x2100 }
        { $_ -in @("off", "normal", "native") } { 0x2200 }
    }
    $enable = $Value -ne 0x2200
    if (-not $enable) {
        $timing = @{Width = 5120; Height = 2160; Frequency = 165}
    } elseif ($Mode -in @("34inch", "full-wide")) {
        $timing = @{Width = 2560; Height = 1080; Frequency = 330}
    } else {
        $timing = @{Width = 1920; Height = 1080; Frequency = 330}
    }
}

if (-not ("LgDualMode.Ddc" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace LgDualMode
{
    public static class Ddc
    {
        private delegate bool MonitorEnumProc(IntPtr hMonitor, IntPtr hdcMonitor, IntPtr lprcMonitor, IntPtr dwData);

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct MONITORINFOEX
        {
            public int cbSize;
            public int rcMonitorLeft;
            public int rcMonitorTop;
            public int rcMonitorRight;
            public int rcMonitorBottom;
            public int rcWorkLeft;
            public int rcWorkTop;
            public int rcWorkRight;
            public int rcWorkBottom;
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

        public struct MonitorRecord
        {
            public string DeviceName;
            public int MonitorIndex;
            public string Description;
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
        private static extern bool SetVCPFeature(IntPtr hMonitor, byte bVCPCode, uint dwNewValue);

        private static List<Tuple<string, PHYSICAL_MONITOR>> OpenPhysicalMonitors()
        {
            List<Tuple<string, PHYSICAL_MONITOR>> monitors = new List<Tuple<string, PHYSICAL_MONITOR>>();
            EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, delegate (IntPtr hMonitor, IntPtr hdcMonitor, IntPtr lprcMonitor, IntPtr dwData)
            {
                MONITORINFOEX info = new MONITORINFOEX();
                info.cbSize = Marshal.SizeOf(typeof(MONITORINFOEX));
                string deviceName = "";
                if (GetMonitorInfo(hMonitor, ref info))
                {
                    deviceName = info.szDevice;
                }

                uint count;
                if (!GetNumberOfPhysicalMonitorsFromHMONITOR(hMonitor, out count) || count == 0)
                {
                    return true;
                }

                PHYSICAL_MONITOR[] physicals = new PHYSICAL_MONITOR[count];
                if (!GetPhysicalMonitorsFromHMONITOR(hMonitor, count, physicals))
                {
                    return true;
                }

                foreach (PHYSICAL_MONITOR physical in physicals)
                {
                    monitors.Add(Tuple.Create(deviceName, physical));
                }
                return true;
            }, IntPtr.Zero);

            return monitors;
        }

        public static MonitorRecord[] ListMonitors()
        {
            List<Tuple<string, PHYSICAL_MONITOR>> opened = OpenPhysicalMonitors();
            List<MonitorRecord> records = new List<MonitorRecord>();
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
                    records.Add(new MonitorRecord {
                        DeviceName = item.Item1,
                        MonitorIndex = index,
                        Description = item.Item2.szPhysicalMonitorDescription
                    });
                }
                return records.ToArray();
            }
            finally
            {
                foreach (Tuple<string, PHYSICAL_MONITOR> item in opened)
                {
                    DestroyPhysicalMonitor(item.Item2.hPhysicalMonitor);
                }
            }
        }

        public static void SetValue(string displayName, int monitorIndex, byte vcpCode, uint value)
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
                        if (!SetVCPFeature(item.Item2.hPhysicalMonitor, vcpCode, value))
                        {
                            throw new InvalidOperationException(
                                "SetVCPFeature failed for " + displayName + "\\Monitor" + monitorIndex +
                                " VCP 0x" + vcpCode.ToString("X2") + " value " + value + ".");
                        }
                        return;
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
    "Compiled DDC/CI bridge."
    exit 0
}

if ($ListMonitors) {
    [LgDualMode.Ddc]::ListMonitors() |
        ForEach-Object {
            "{0}\Monitor{1} - {2}" -f $_.DeviceName, $_.MonitorIndex, $_.Description
        }
    exit 0
}

if (-not $Mode -and -not $PSBoundParameters.ContainsKey('Value')) {
    throw "Specify -Mode on, -Mode off, or a raw -VcpCode and -Value."
}

$autoDetect = -not $Display -or $Display -eq 'Auto'
$Display = Resolve-LGDisplay $Display
$parts = Get-DisplayParts $Display
$valueHex = "0x{0:X4}" -f $Value

if ($WhatIf) {
    "Would set {0}\Monitor{1} VCP 0x{2:X2} to {3} ({4})" -f $parts.Base, $parts.MonitorIndex, $VcpCode, $Value, $valueHex
} else {
    [LgDualMode.Ddc]::SetValue($parts.Base, $parts.MonitorIndex, $VcpCode, $Value)
    "Set {0}\Monitor{1} VCP 0x{2:X2} to {3} ({4})" -f $parts.Base, $parts.MonitorIndex, $VcpCode, $Value, $valueHex
}

if ($ApplyTiming) {
    if (-not $WhatIf) { Start-Sleep -Seconds 2 }
    if (-not $enable) {
        if ($WhatIf) {
            "Would enable Windows Extend"
        } else {
            DisplaySwitch.exe /extend
            Start-Sleep -Seconds 2
        }
    }
    # Windows may renumber displays as the LG advertises its new timings.
    $target = if ($autoDetect) { 'Auto' } else { $parts.Base }
    & (Join-Path $PSScriptRoot 'Set-WindowsDisplayMode.ps1') -Display $target @timing -WhatIf:$WhatIf
}
