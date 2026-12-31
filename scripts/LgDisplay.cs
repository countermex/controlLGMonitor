using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

namespace LgDdcAlt
{
    public class Screen
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct DisplayDevice
        {
            public int Size;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Name;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Description;
            public int Flags;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Id;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Key;
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern bool EnumDisplayDevices(string name, int index, ref DisplayDevice device, int flags);

        public string Name;
        public string Gpu;
        public string Vendor;
        public string Monitor;

        // PnP IDs recorded by Windows for this same UltraGear in different modes.
        public bool KnownLg
        {
            get { return Monitor == "GSM7862" || Monitor == "GSM7869" || Monitor == "GSM786C" || Monitor == "GSM786F"; }
        }

        public static Screen Find(string name)
        {
            var matches = Array.FindAll(Active(), s => String.Equals(s.Name, name, StringComparison.OrdinalIgnoreCase));
            if (matches.Length != 1)
                throw new InvalidOperationException("Expected one active monitor on " + name + ". Check Windows Extend mode.");
            return matches[0];
        }

        public static byte[] Packet(byte source, byte code, ushort value)
        {
            var packet = new byte[] { 0x6E, source, 0x84, 0x03, code, (byte)(value >> 8), (byte)value, 0 };
            for (int i = 0; i < 7; i++) packet[7] ^= packet[i];
            return packet;
        }

        public static Screen[] Active()
        {
            var screens = new List<Screen>();
            var gpu = new DisplayDevice { Size = Marshal.SizeOf(typeof(DisplayDevice)) };
            for (int i = 0; EnumDisplayDevices(null, i, ref gpu, 0); i++)
            {
                if ((gpu.Flags & 1) == 0) continue;
                var monitor = new DisplayDevice { Size = gpu.Size };
                for (int j = 0; EnumDisplayDevices(gpu.Name, j, ref monitor, 0); j++)
                {
                    if ((monitor.Flags & 1) == 0) continue;
                    string[] id = monitor.Id.Split('\\');
                    screens.Add(new Screen {
                        Name = gpu.Name, Gpu = gpu.Description,
                        Vendor = gpu.Id.Contains("VEN_1002") ? "AMD" :
                                 gpu.Id.Contains("VEN_10DE") ? "NVIDIA" : "Unknown",
                        Monitor = id.Length > 1 ? id[1] : monitor.Id
                    });
                }
            }
            return screens.ToArray();
        }
    }

    // ADL's DDCBlockAccess takes the complete wire packet and a logical display
    // index, not a physical I2C bus number. See AMD's Sample/DDCBlockAccess.
    public static class Adl
    {
        private const string Dll = "atiadlxx.dll";
        private const int ConnectedAndMapped = 3;

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
        private struct AdapterInfo
        {
            public int Size, Index;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Udid;
            public int Bus, Device, Function, Vendor;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Gpu;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Name;
            public int Present, Exist;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string DriverPath;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string DriverPathExt;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Pnp;
            public int OsIndex;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
        private struct DisplayInfo
        {
            public int Index, PhysicalIndex, Adapter, PhysicalAdapter, Controller;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Name;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Manufacturer;
            public int Type, Output, Connector, Mask, Flags;
        }

        private delegate IntPtr Allocator(int size);
        private static readonly Allocator Allocate = Marshal.AllocHGlobal;

        [DllImport(Dll)] private static extern int ADL2_Main_Control_Create(Allocator allocate, int connected, out IntPtr context);
        [DllImport(Dll)] private static extern int ADL2_Main_Control_Destroy(IntPtr context);
        [DllImport(Dll)] private static extern int ADL2_Adapter_NumberOfAdapters_Get(IntPtr context, out int count);
        [DllImport(Dll)] private static extern int ADL2_Adapter_AdapterInfo_Get(IntPtr context, [Out] AdapterInfo[] adapters, int size);
        [DllImport(Dll)] private static extern int ADL2_Display_DisplayInfo_Get(IntPtr context, int adapter, out int count, out IntPtr displays, int force);
        [DllImport(Dll)] private static extern int ADL2_Display_DDCBlockAccess_Get(IntPtr context, int adapter, int display,
            int options, int command, int length, [In] byte[] send, ref int received, [Out] byte[] reply);

        private static void Check(int status, string operation)
        {
            if (status != 0) throw new InvalidOperationException(operation + " failed (AMD ADL status " + status + ").");
        }

        private static void Transfer(IntPtr context, DisplayInfo display, byte[] request, byte[] reply)
        {
            int size = reply == null ? 0 : reply.Length;
            Check(ADL2_Display_DDCBlockAccess_Get(context, display.Adapter, display.Index, 0, 0,
                request.Length, request, ref size, reply), "DDC block access");
            if (reply != null && size != reply.Length)
                throw new InvalidOperationException("Short AMD DDC reply: " + size + " bytes.");
        }

        private static int ReadInput(IntPtr context, DisplayInfo display)
        {
            // MCCS Get VCP 0x60 (current input), with the standard host address.
            Transfer(context, display, new byte[] { 0x6E, 0x51, 0x82, 0x01, 0x60, 0xDC }, null);
            Thread.Sleep(60);
            var reply = new byte[11];
            Transfer(context, display, new byte[] { 0x6F }, reply);
            byte checksum = 0x50;
            foreach (byte b in reply) checksum ^= b;
            if (checksum != 0 || reply[0] != 0x6E || reply[1] != 0x88 ||
                reply[2] != 2 || reply[3] != 0 || reply[4] != 0x60)
                throw new InvalidOperationException("Invalid input VCP reply: " + BitConverter.ToString(reply));
            return (reply[8] << 8) | reply[9];
        }

        private static DisplayInfo FindDisplay(IntPtr context, Screen screen)
        {
            int count;
            Check(ADL2_Adapter_NumberOfAdapters_Get(context, out count), "Adapter count");
            var adapters = new AdapterInfo[count];
            Check(ADL2_Adapter_AdapterInfo_Get(context, adapters, count * Marshal.SizeOf(typeof(AdapterInfo))), "Adapter enumeration");
            var matches = Array.FindAll(adapters, a => a.Present != 0 &&
                String.Equals(a.Name, screen.Name, StringComparison.OrdinalIgnoreCase));
            if (matches.Length != 1)
                throw new InvalidOperationException("No unique AMD adapter for " + screen.Name);

            int adapter = matches[0].Index;
            var mapped = new List<DisplayInfo>();
            IntPtr data = IntPtr.Zero;
            try
            {
                int n;
                Check(ADL2_Display_DisplayInfo_Get(context, adapter, out n, out data, 0), "Display enumeration");
                for (int j = 0; j < n; j++)
                {
                    var ptr = IntPtr.Add(data, j * Marshal.SizeOf(typeof(DisplayInfo)));
                    var display = (DisplayInfo)Marshal.PtrToStructure(ptr, typeof(DisplayInfo));
                    // The driver also returns displays belonging to other outputs on this GPU.
                    if (display.Adapter == adapter && (display.Flags & ConnectedAndMapped) == ConnectedAndMapped)
                        mapped.Add(display);
                }
            }
            finally { Marshal.FreeHGlobal(data); }
            if (mapped.Count != 1)
                throw new InvalidOperationException("Expected one connected and mapped AMD display on " + screen.Name);
            return mapped[0];
        }

        public static string Run(Screen screen, bool probe, byte[] packet)
        {
            if (!Environment.Is64BitProcess)
                throw new InvalidOperationException("Run the AMD bridge with 64-bit PowerShell.");
            IntPtr context;
            Check(ADL2_Main_Control_Create(Allocate, 1, out context), "ADL initialization");
            try
            {
                var display = FindDisplay(context, screen);
                string route = String.Format("AMD ADL adapter {0}, display {1} ({2})", display.Adapter, display.Index, display.Name);
                if (probe) return route + " VCP 0x60 = 0x" + ReadInput(context, display).ToString("X4");
                if (packet != null)
                {
                    var current = Screen.Find(screen.Name);
                    if (current.Monitor != screen.Monitor || current.Gpu != screen.Gpu)
                        throw new InvalidOperationException("Monitor mapping changed. Retry after Windows finishes switching displays.");
                    Transfer(context, display, packet, null);
                }
                return route;
            }
            finally { ADL2_Main_Control_Destroy(context); }
        }
    }
}
