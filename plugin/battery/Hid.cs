using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

// Enumeracion HID y feature reports (protocolo Razer, 90 bytes).
// Validado contra Razer Basilisk V3 Pro (1532:00AB por HyperSpeed).

public static class Hid
{
    [DllImport("hid.dll")] static extern void HidD_GetHidGuid(out Guid g);
    [DllImport("hid.dll")] static extern bool HidD_GetAttributes(IntPtr h, ref HIDD_ATTRIBUTES a);
    [DllImport("hid.dll")] static extern bool HidD_GetPreparsedData(IntPtr h, out IntPtr pp);
    [DllImport("hid.dll")] static extern bool HidD_FreePreparsedData(IntPtr pp);
    [DllImport("hid.dll")] static extern int HidP_GetCaps(IntPtr pp, ref HIDP_CAPS caps);
    [DllImport("hid.dll")] static extern bool HidD_GetProductString(IntPtr h, byte[] buf, int len);
    [DllImport("hid.dll")] static extern bool HidD_SetFeature(IntPtr h, byte[] buf, int len);
    [DllImport("hid.dll")] static extern bool HidD_GetFeature(IntPtr h, byte[] buf, int len);

    [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr SetupDiGetClassDevs(ref Guid g, IntPtr enumerator, IntPtr hwnd, uint flags);
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool SetupDiEnumDeviceInterfaces(IntPtr set, IntPtr devInfo, ref Guid g, uint index, ref SP_DEVICE_INTERFACE_DATA data);
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr set, ref SP_DEVICE_INTERFACE_DATA data, IntPtr detail, int size, out int required, IntPtr devInfo);
    [DllImport("setupapi.dll")] static extern bool SetupDiDestroyDeviceInfoList(IntPtr set);

    [StructLayout(LayoutKind.Sequential)]
    public struct SP_DEVICE_INTERFACE_DATA { public int cbSize; public Guid InterfaceClassGuid; public int Flags; public IntPtr Reserved; }
    [StructLayout(LayoutKind.Sequential)]
    public struct HIDD_ATTRIBUTES { public int Size; public ushort VendorID; public ushort ProductID; public ushort VersionNumber; }
    [StructLayout(LayoutKind.Sequential)]
    public struct HIDP_CAPS
    {
        public ushort Usage, UsagePage, InputReportByteLength, OutputReportByteLength, FeatureReportByteLength;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 17)] public ushort[] Reserved;
        public ushort NumberLinkCollectionNodes, NumberInputButtonCaps, NumberInputValueCaps, NumberInputDataIndices,
                      NumberOutputButtonCaps, NumberOutputValueCaps, NumberOutputDataIndices,
                      NumberFeatureButtonCaps, NumberFeatureValueCaps, NumberFeatureDataIndices;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr CreateFile(string name, uint access, uint share, IntPtr sa, uint disposition, uint flags, IntPtr tmpl);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool CloseHandle(IntPtr h);

    public class HidDevice
    {
        public string Path;
        public ushort Vid, Pid;
        public ushort UsagePage, Usage;
        public int InLen, OutLen, FeatLen;
        public string Product;
        public override string ToString()
        {
            return string.Format("VID_{0:X4} PID_{1:X4} UP_{2:X4} U_{3:X4} in={4} out={5} feat={6} {7}",
                Vid, Pid, UsagePage, Usage, InLen, OutLen, FeatLen, Path);
        }
    }

    // Localiza el inicio de la cadena UTF-16 "\\?\" dentro del buffer de detalle.
    static int FindPathStart(IntPtr buf, int len)
    {
        for (int i = 0; i + 7 < len; i += 2)
        {
            if (Marshal.ReadByte(buf, i) == 0x5C && Marshal.ReadByte(buf, i + 1) == 0x00 &&
                Marshal.ReadByte(buf, i + 2) == 0x5C && Marshal.ReadByte(buf, i + 3) == 0x00 &&
                Marshal.ReadByte(buf, i + 4) == 0x3F && Marshal.ReadByte(buf, i + 5) == 0x00 &&
                Marshal.ReadByte(buf, i + 6) == 0x5C && Marshal.ReadByte(buf, i + 7) == 0x00)
                return i;
        }
        return -1;
    }

    public static List<HidDevice> Enumerate()
    {
        var list = new List<HidDevice>();
        Guid guid; HidD_GetHidGuid(out guid);
        IntPtr set = SetupDiGetClassDevs(ref guid, IntPtr.Zero, IntPtr.Zero, 0x12); // PRESENT | DEVICEINTERFACE
        if (set == IntPtr.Zero || set.ToInt64() == -1) return list;
        try
        {
            for (uint i = 0; ; i++)
            {
                var did = new SP_DEVICE_INTERFACE_DATA();
                did.cbSize = Marshal.SizeOf(typeof(SP_DEVICE_INTERFACE_DATA));
                if (!SetupDiEnumDeviceInterfaces(set, IntPtr.Zero, ref guid, i, ref did)) break;

                int required;
                SetupDiGetDeviceInterfaceDetail(set, ref did, IntPtr.Zero, 0, out required, IntPtr.Zero);
                if (required <= 0) continue;
                IntPtr buf = Marshal.AllocHGlobal(required);
                try
                {
                    Marshal.WriteInt32(buf, IntPtr.Size == 8 ? 8 : 6);
                    if (!SetupDiGetDeviceInterfaceDetail(set, ref did, buf, required, out required, IntPtr.Zero)) continue;
                    int off = FindPathStart(buf, required);
                    if (off < 0) continue;
                    string path = Marshal.PtrToStringUni(IntPtr.Add(buf, off));
                    if (string.IsNullOrEmpty(path)) continue;

                    IntPtr h = CreateFile(path, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
                    if (h.ToInt64() == -1) continue;
                    try
                    {
                        var attr = new HIDD_ATTRIBUTES(); attr.Size = Marshal.SizeOf(typeof(HIDD_ATTRIBUTES));
                        if (!HidD_GetAttributes(h, ref attr)) continue;
                        IntPtr pp;
                        var caps = new HIDP_CAPS();
                        caps.Reserved = new ushort[17];
                        if (!HidD_GetPreparsedData(h, out pp)) continue;
                        int rc; try { rc = HidP_GetCaps(pp, ref caps); } finally { HidD_FreePreparsedData(pp); }
                        if (rc != 0x110000) continue;

                        var sb = new byte[254];
                        string prod = "";
                        if (HidD_GetProductString(h, sb, sb.Length))
                            prod = Encoding.Unicode.GetString(sb).TrimEnd('\0');

                        list.Add(new HidDevice
                        {
                            Path = path, Vid = attr.VendorID, Pid = attr.ProductID,
                            UsagePage = caps.UsagePage, Usage = caps.Usage,
                            InLen = caps.InputReportByteLength, OutLen = caps.OutputReportByteLength,
                            FeatLen = caps.FeatureReportByteLength, Product = prod
                        });
                    }
                    finally { CloseHandle(h); }
                }
                finally { Marshal.FreeHGlobal(buf); }
            }
        }
        finally { SetupDiDestroyDeviceInfoList(set); }
        return list;
    }

    public static IntPtr OpenSync(string path, uint access)
    {
        // GENERIC_READ 0x80000000, GENERIC_WRITE 0x40000000, FILE_SHARE 3
        return CreateFile(path, access, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
    }

    public static IntPtr Open(string path)
    {
        // lectura + escritura, FILE_FLAG_OVERLAPPED
        return CreateFile(path, 0x80000000 | 0x40000000, 3, IntPtr.Zero, 3, 0x40000000, IntPtr.Zero);
    }

    public static bool SendFeature(IntPtr h, byte[] buf, int len) { return HidD_SetFeature(h, buf, len); }

    public static byte[] GetFeature(IntPtr h, int len)
    {
        var b = new byte[len];
        if (!HidD_GetFeature(h, b, len)) return null;
        return b;
    }
}
