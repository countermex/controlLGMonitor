param(
    [switch]$PhysicalMonitor,
    [switch]$ListCandidates,
    [string]$DdcModelPattern = "WK95U"
)

$ErrorActionPreference = "Stop"

# Identifies the GX9 by its stable DDC capabilities-string model tag instead of by current/
# supported resolution. Resolve-LG45GX950ADisplay.ps1 (the original resolver) scores displays
# by resolution match, which a second monitor that happens to also run high-refresh 1080p can
# tie or beat - this script sidesteps that entirely by matching the monitor's own reported
# identity, confirmed stable across repeated probes and cross-checked against actual mode
# support (5120x2160 available): "\\.\DISPLAY1 ... model(WK95U)" == the GX9, distinct from
# "\\.\DISPLAY2 ... model(LEMON24)" == a different (Samsung) monitor.
if (-not ("LgGX9Resolver.Native" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace LgGX9Resolver
{
    public static class Native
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
        private static extern bool GetCapabilitiesStringLength(IntPtr hMonitor, out uint pdwCapabilitiesStringLengthInCharacters);

        [DllImport("dxva2.dll", CharSet = CharSet.Ansi)]
        private static extern bool CapabilitiesRequestAndCapabilitiesReply(IntPtr hMonitor, System.Text.StringBuilder pszASCIICapabilitiesString, uint dwCapabilitiesStringLengthInCharacters);

        public struct DdcIdentity
        {
            public string DeviceName;
            public int MonitorIndex;
            public string Capabilities;
        }

        public static DdcIdentity[] ListDdcIdentities()
        {
            List<Tuple<string, PHYSICAL_MONITOR>> opened = new List<Tuple<string, PHYSICAL_MONITOR>>();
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

                foreach (PHYSICAL_MONITOR p in physicals)
                {
                    opened.Add(Tuple.Create(deviceName, p));
                }
                return true;
            }, IntPtr.Zero);

            List<DdcIdentity> result = new List<DdcIdentity>();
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

                    string caps = "";
                    uint len;
                    if (GetCapabilitiesStringLength(item.Item2.hPhysicalMonitor, out len) && len > 0)
                    {
                        System.Text.StringBuilder sb = new System.Text.StringBuilder((int)len);
                        if (CapabilitiesRequestAndCapabilitiesReply(item.Item2.hPhysicalMonitor, sb, len))
                        {
                            caps = sb.ToString();
                        }
                    }

                    result.Add(new DdcIdentity { DeviceName = item.Item1, MonitorIndex = index, Capabilities = caps });
                }
            }
            finally
            {
                foreach (Tuple<string, PHYSICAL_MONITOR> item in opened)
                {
                    DestroyPhysicalMonitor(item.Item2.hPhysicalMonitor);
                }
            }
            return result.ToArray();
        }
    }
}
"@
}

$ddcMatches = [LgGX9Resolver.Native]::ListDdcIdentities() |
    Where-Object { $_.Capabilities -match [regex]::Escape("model($DdcModelPattern)") }

if (-not $ddcMatches -or @($ddcMatches).Count -eq 0) {
    throw "No display advertised DDC model($DdcModelPattern). Run this script with -ListCandidates, or check Resolve-LG45GX950ADisplay.ps1 -ListCandidates for the resolution-based fallback."
}

$match = @($ddcMatches)[0]

if ($ListCandidates) {
    "{0}\Monitor{1} - matched DDC model($DdcModelPattern)" -f $match.DeviceName, $match.MonitorIndex
    exit 0
}

if ($PhysicalMonitor) {
    "{0}\Monitor{1}" -f $match.DeviceName, $match.MonitorIndex
} else {
    $match.DeviceName
}
