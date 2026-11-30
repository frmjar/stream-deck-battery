using System;
using System.Collections.Concurrent;
using System.Runtime.InteropServices;
using System.Threading;

// Escritura sincrona + lector de informes de entrada con handle solapado.
// Validado contra el dongle HyperX Cloud Alpha Wireless (03F0:098D, 21 BB <cmd>, 31 bytes).

public static class Hid2
{
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern IntPtr CreateFile(string name, uint access, uint share, IntPtr sa, uint disposition, uint flags, IntPtr tmpl);
    [DllImport("kernel32.dll", SetLastError = true)] public static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", SetLastError = true)] public static extern bool ReadFile(IntPtr h, byte[] buf, int n, out int read, IntPtr ov);
    [DllImport("kernel32.dll", SetLastError = true)] public static extern bool WriteFile(IntPtr h, byte[] buf, int n, out int written, IntPtr ov);
    [DllImport("kernel32.dll", SetLastError = true)] public static extern bool CancelIo(IntPtr h);
    [DllImport("kernel32.dll")] public static extern IntPtr CreateEvent(IntPtr sa, bool manual, bool initial, IntPtr name);
    [DllImport("kernel32.dll")] public static extern uint WaitForSingleObject(IntPtr h, uint ms);
    [DllImport("kernel32.dll", SetLastError = true)] public static extern bool GetOverlappedResult(IntPtr h, IntPtr ov, out int transferred, bool wait);

    [StructLayout(LayoutKind.Sequential)]
    struct OVERLAPPED { public IntPtr Internal, InternalHigh; public int Offset, OffsetHigh; public IntPtr hEvent; }

    public static IntPtr OpenSync(string path, uint access)
    {
        return CreateFile(path, access, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
    }

    public static bool WriteSync(IntPtr h, byte[] buf)
    {
        int w;
        return WriteFile(h, buf, buf.Length, out w, IntPtr.Zero);
    }

    // Lectura solapada con timeout; null si no llega nada a tiempo.
    // Exige un handle abierto con FILE_FLAG_OVERLAPPED.
    public static byte[] ReadT(IntPtr h, int len, int timeoutMs)
    {
        var buf = new byte[len];
        IntPtr ev = CreateEvent(IntPtr.Zero, true, false, IntPtr.Zero);
        var ov = new OVERLAPPED { hEvent = ev };
        IntPtr ovp = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(OVERLAPPED)));
        try
        {
            Marshal.StructureToPtr(ov, ovp, false);
            int read;
            bool ok = ReadFile(h, buf, len, out read, ovp);
            if (!ok)
            {
                int err = Marshal.GetLastWin32Error();
                if (err != 997) return null; // ERROR_IO_PENDING
                uint w = WaitForSingleObject(ev, (uint)timeoutMs);
                if (w != 0) { CancelIo(h); return null; } // WAIT_TIMEOUT
                if (!GetOverlappedResult(h, ovp, out read, false)) return null;
            }
            if (read <= 0) return null;
            if (read < len) Array.Resize(ref buf, read);
            return buf;
        }
        finally
        {
            Marshal.FreeHGlobal(ovp);
            CloseHandle(ev);
        }
    }

    public class PollingReader
    {
        volatile IntPtr _h; int _len; Thread _t; volatile bool _stop;
        public readonly ConcurrentQueue<byte[]> Reports = new ConcurrentQueue<byte[]>();

        public void Start(IntPtr h, int len)
        {
            _h = h; _len = len;
            _stop = false;
            if (_t != null) { _stop = true; }
            _stop = false;
            _t = new Thread(Loop) { IsBackground = true };
            _t.Start();
        }

        void Loop()
        {
            while (!_stop)
            {
                var b = ReadT(_h, _len, 300);
                if (b != null) Reports.Enqueue(b);
            }
        }

        public void Stop() { _stop = true; }
    }

    public static byte[] WaitFor(PollingReader r, Func<byte[], bool> match, int timeoutMs)
    {
        var sw = System.Diagnostics.Stopwatch.StartNew();
        while (sw.ElapsedMilliseconds < timeoutMs)
        {
            byte[] b;
            while (r.Reports.TryDequeue(out b))
            {
                if (match(b)) return b;
            }
            Thread.Sleep(10);
        }
        return null;
    }

    public static string Hex(byte[] b)
    {
        if (b == null) return "(null)";
        var sb = new System.Text.StringBuilder();
        for (int i = 0; i < b.Length; i++) { if (i > 0) sb.Append(' '); sb.Append(b[i].ToString("X2")); }
        return sb.ToString();
    }
}
