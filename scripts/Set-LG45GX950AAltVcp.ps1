param(
    [byte]$VcpCode,

    [uint16]$Value,

    [string]$Display = "Auto",

    [byte]$SourceAddress = 0x50,

    [switch]$Probe,
    [switch]$WhatIf,
    [switch]$CompileOnly
)

$ErrorActionPreference = "Stop"

function Normalize-DisplayName {
    param([string]$Name)

    if ((-not $Name) -or $Name -eq "Auto") {
        $resolver = Join-Path $PSScriptRoot "Resolve-LG45GX950ADisplay.ps1"
        return (& $resolver)
    }
    if ($Name -match '^(\\\\\.\\DISPLAY\d+)(\\Monitor0)?$') {
        return $Matches[1]
    }
    if ($Name -match '^(DISPLAY\d+)$') {
        return "\\.\$Name"
    }
    return $Name
}

if ($Probe -and ($CompileOnly -or $WhatIf -or $PSBoundParameters.ContainsKey('VcpCode') -or $PSBoundParameters.ContainsKey('Value'))) {
    throw "Use -Probe alone or with -Display."
}
if (-not ($CompileOnly -or $Probe) -and -not ($PSBoundParameters.ContainsKey('VcpCode') -and $PSBoundParameters.ContainsKey('Value'))) {
    throw "Missing -VcpCode. Example: -VcpCode 0xF4 -Value 7."
}

if (-not ("LgDdcAlt.Screen" -as [type])) {
    Add-Type -Path (Join-Path $PSScriptRoot "LgDisplay.cs")
}

if (-not $CompileOnly) {
    $displayName = Normalize-DisplayName $Display
    $screen = [LgDdcAlt.Screen]::Find($displayName)
    "{0} ({1}) on {2}" -f $screen.Name, $screen.Monitor, $screen.Gpu

    if ($Probe) {
        if ($screen.Vendor -eq "AMD") {
            [LgDdcAlt.Adl]::Run($screen, $true, $null)
        } else {
            & (Join-Path $PSScriptRoot "Get-LGVcpValue.ps1") -Display $displayName -VcpCode 0x60
        }
        return
    }

    if ($screen.Monitor -notlike 'GSM*') {
        throw "Refusing LG commands on $($screen.Monitor). Run diagnostics\lg-detect-display.bat."
    }
    $packet = [LgDdcAlt.Screen]::Packet($SourceAddress, $VcpCode, $Value)
    $payloadText = [BitConverter]::ToString($packet).Replace('-', ' ')
    $description = "VCP 0x{0:X2} = {1} via {2}" -f $VcpCode, $Value, $payloadText
    if ($screen.Vendor -eq "AMD") {
        if ($WhatIf) {
            [LgDdcAlt.Adl]::Run($screen, $false, $null)
            "Would send $description"
        } else {
            [LgDdcAlt.Adl]::Run($screen, $false, $packet)
            "Sent $description"
        }
        return
    }
    if ($screen.Vendor -ne "NVIDIA") { throw "Unsupported GPU: $($screen.Gpu)." }
    if ($WhatIf) {
        "Would send $description using NVIDIA NvAPI"
        return
    }
}

if (-not ("LgDdcAlt.NvapiVcp" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;

namespace LgDdcAlt
{
    public static class NvapiVcp
    {
        private const uint NvAPI_InitializeId = 0x0150E828;
        private const uint NvAPI_UnloadId = 0xD22BDD7E;
        private const uint NvAPI_GetErrorMessageId = 0x6C2D048C;
        private const uint NvAPI_GetAssociatedNvidiaDisplayHandleId = 0x35C29134;
        private const uint NvAPI_GetPhysicalGPUsFromDisplayId = 0x34EF9506;
        private const uint NvAPI_GetAssociatedDisplayOutputIdId = 0xD995937E;
        private const uint NvAPI_I2CWriteId = 0x0E812EB07;
        private const int NVAPI_OK = 0;
        private const uint NVAPI_I2C_SPEED_DEPRECATED = 0xFFFF;
        private const uint NVAPI_I2C_SPEED_33KHZ = 3;

        [DllImport("nvapi64.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern IntPtr nvapi_QueryInterface(uint functionId);

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int InitializeDelegate();

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int UnloadDelegate();

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int GetErrorMessageDelegate(int status, StringBuilder message);

        [UnmanagedFunctionPointer(CallingConvention.Cdecl, CharSet = CharSet.Ansi)]
        private delegate int GetAssociatedNvidiaDisplayHandleDelegate(string displayName, out IntPtr displayHandle);

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int GetPhysicalGPUsFromDisplayDelegate(IntPtr displayHandle, [Out] IntPtr[] gpuHandles, out uint gpuCount);

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int GetAssociatedDisplayOutputIdDelegate(IntPtr displayHandle, out uint outputId);

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate int I2CWriteDelegate(IntPtr gpuHandle, ref NV_I2C_INFO i2cInfo);

        [StructLayout(LayoutKind.Sequential)]
        private struct NV_I2C_INFO
        {
            public uint version;
            public uint displayMask;
            public byte bIsDDCPort;
            public byte i2cDevAddress;
            public IntPtr pbI2cRegAddress;
            public uint regAddrSize;
            public IntPtr pbData;
            public uint cbSize;
            public uint i2cSpeed;
            public uint i2cSpeedKhz;
            public byte portId;
            public uint bIsPortIdSet;
        }

        private static T Get<T>(uint id) where T : class
        {
            IntPtr ptr = nvapi_QueryInterface(id);
            if (ptr == IntPtr.Zero)
            {
                throw new InvalidOperationException(String.Format("NvAPI function 0x{0:X8} is unavailable.", id));
            }
            return Marshal.GetDelegateForFunctionPointer(ptr, typeof(T)) as T;
        }

        private static string ErrorText(int status)
        {
            try
            {
                StringBuilder message = new StringBuilder(64);
                Get<GetErrorMessageDelegate>(NvAPI_GetErrorMessageId)(status, message);
                if (message.Length > 0)
                {
                    return message.ToString();
                }
            }
            catch
            {
            }
            return "NvAPI status " + status;
        }

        private static void Check(int status, string operation)
        {
            if (status != NVAPI_OK)
            {
                throw new InvalidOperationException(operation + " failed: " + ErrorText(status));
            }
        }

        public static void SetVcp(string displayName, byte[] packet)
        {
            InitializeDelegate initialize = Get<InitializeDelegate>(NvAPI_InitializeId);
            UnloadDelegate unload = Get<UnloadDelegate>(NvAPI_UnloadId);

            Check(initialize(), "NvAPI_Initialize");
            try
            {
                IntPtr displayHandle;
                Check(Get<GetAssociatedNvidiaDisplayHandleDelegate>(NvAPI_GetAssociatedNvidiaDisplayHandleId)(displayName, out displayHandle),
                    "NvAPI_GetAssociatedNvidiaDisplayHandle(" + displayName + ")");

                IntPtr[] gpuHandles = new IntPtr[64];
                uint gpuCount;
                Check(Get<GetPhysicalGPUsFromDisplayDelegate>(NvAPI_GetPhysicalGPUsFromDisplayId)(displayHandle, gpuHandles, out gpuCount),
                    "NvAPI_GetPhysicalGPUsFromDisplay");
                if (gpuCount == 0)
                {
                    throw new InvalidOperationException("NvAPI found no physical GPU for " + displayName + ".");
                }

                uint outputId;
                Check(Get<GetAssociatedDisplayOutputIdDelegate>(NvAPI_GetAssociatedDisplayOutputIdId)(displayHandle, out outputId),
                    "NvAPI_GetAssociatedDisplayOutputId");

                GCHandle frame = GCHandle.Alloc(packet, GCHandleType.Pinned);
                try
                {
                    NV_I2C_INFO i2c = new NV_I2C_INFO();
                    i2c.version = (uint)Marshal.SizeOf(typeof(NV_I2C_INFO)) | (3u << 16);
                    i2c.displayMask = outputId;
                    i2c.bIsDDCPort = 1;
                    i2c.i2cDevAddress = packet[0];
                    i2c.pbI2cRegAddress = IntPtr.Add(frame.AddrOfPinnedObject(), 1);
                    i2c.regAddrSize = 1;
                    i2c.pbData = IntPtr.Add(frame.AddrOfPinnedObject(), 2);
                    i2c.cbSize = (uint)(packet.Length - 2);
                    i2c.i2cSpeed = NVAPI_I2C_SPEED_DEPRECATED;
                    i2c.i2cSpeedKhz = NVAPI_I2C_SPEED_33KHZ;
                    i2c.portId = 0;
                    i2c.bIsPortIdSet = 0;

                    Check(Get<I2CWriteDelegate>(NvAPI_I2CWriteId)(gpuHandles[0], ref i2c), "NvAPI_I2CWrite");
                }
                finally
                {
                    frame.Free();
                }
            }
            finally
            {
                unload();
            }
        }
    }
}
"@
}

if ($CompileOnly) {
    "Compiled AMD ADL and NVIDIA NvAPI bridges."
    return
}

[LgDdcAlt.NvapiVcp]::SetVcp($displayName, $packet)
"Sent $description using NVIDIA NvAPI"
