param(
    [ValidateSet("hdmi1", "hdmi2", "dp", "usbc", "usb-c")]
    [string]$Target,

    [string]$Display = "Auto",

    [byte]$SourceAddress = 0x50,

    [switch]$ListCodes,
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

function Normalize-DisplayName {
    param([string]$Name)

    if ((-not $Name) -or $Name -eq "Auto") {
        $resolver = Join-Path $PSScriptRoot "Resolve-LG45GX950ADisplay.ps1"
        return (& $resolver)
    }
    if ($Name -match '^(\\\\\.\\DISPLAY\d+)') {
        return $Matches[1]
    }
    if ($Name -match '^(DISPLAY\d+)$') {
        return "\\.\$Name"
    }
    return $Name
}

if ((-not $CompileOnly) -and (-not $Target)) {
    throw "Missing -Target. Use one of: hdmi1, hdmi2, dp, usbc."
}

if ($Target) {
    $displayName = Normalize-DisplayName $Display
    $value = [byte]$inputCodes[$Target]
    $high = [byte]0x00
    $checksum = [byte](0x6E -bxor $SourceAddress -bxor 0x84 -bxor 0x03 -bxor 0xF4 -bxor $high -bxor $value)
    $payloadText = ("reg=0x{0:X2} data=84 03 F4 00 {1:X2} {2:X2}" -f $SourceAddress, $value, $checksum)

    if ($WhatIf) {
        "Would switch $displayName to $Target (0x{0:X2} / {1}) via $payloadText" -f $value, $value
        exit 0
    }
}

if (-not ("LgDdcAlt.Nvapi" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;

namespace LgDdcAlt
{
    public static class Nvapi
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

        public static void SwitchInput(string displayName, byte sourceAddress, byte inputValue)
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

                byte[] payload = new byte[6];
                payload[0] = 0x84;
                payload[1] = 0x03;
                payload[2] = 0xF4;
                payload[3] = 0x00;
                payload[4] = inputValue;
                payload[5] = (byte)(0x6E ^ sourceAddress ^ payload[0] ^ payload[1] ^ payload[2] ^ payload[3] ^ payload[4]);

                GCHandle regHandle = GCHandle.Alloc(new byte[] { sourceAddress }, GCHandleType.Pinned);
                GCHandle payloadHandle = GCHandle.Alloc(payload, GCHandleType.Pinned);
                try
                {
                    NV_I2C_INFO i2c = new NV_I2C_INFO();
                    i2c.version = (uint)Marshal.SizeOf(typeof(NV_I2C_INFO)) | (3u << 16);
                    i2c.displayMask = outputId;
                    i2c.bIsDDCPort = 1;
                    i2c.i2cDevAddress = 0x6E;
                    i2c.pbI2cRegAddress = regHandle.AddrOfPinnedObject();
                    i2c.regAddrSize = 1;
                    i2c.pbData = payloadHandle.AddrOfPinnedObject();
                    i2c.cbSize = (uint)payload.Length;
                    i2c.i2cSpeed = NVAPI_I2C_SPEED_DEPRECATED;
                    i2c.i2cSpeedKhz = NVAPI_I2C_SPEED_33KHZ;
                    i2c.portId = 0;
                    i2c.bIsPortIdSet = 0;

                    Check(Get<I2CWriteDelegate>(NvAPI_I2CWriteId)(gpuHandles[0], ref i2c), "NvAPI_I2CWrite");
                }
                finally
                {
                    if (payloadHandle.IsAllocated) payloadHandle.Free();
                    if (regHandle.IsAllocated) regHandle.Free();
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
    "Compiled embedded NvAPI bridge."
    exit 0
}

[LgDdcAlt.Nvapi]::SwitchInput($displayName, $SourceAddress, $value)
"Switched $displayName to $Target (0x{0:X2} / {1}) via $payloadText" -f $value, $value
