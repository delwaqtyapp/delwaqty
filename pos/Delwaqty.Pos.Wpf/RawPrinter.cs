using System;
using System.Runtime.InteropServices;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Sends raw bytes to a Windows print queue. The receipt itself goes through
    /// WPF's PrintDialog, which turns a visual into a graphics job — that cannot
    /// carry an ESC/POS pulse, so the drawer needs this one narrow RAW path and
    /// nothing else in the app uses it.
    /// </summary>
    internal static class RawPrinter
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct DocInfoA
        {
            public IntPtr pDocName;
            public IntPtr pOutputFile;
            public IntPtr pDataType;
        }

        // Unicode entry points on purpose: a queue name in Arabic must not be
        // converted through the system ANSI code page (it would open the wrong
        // queue or fail with 1801). The printer names in these shops are Arabic.
        [DllImport("winspool.drv", EntryPoint = "OpenPrinterW", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool OpenPrinter(string src, out IntPtr hPrinter, IntPtr pd);

        [DllImport("winspool.drv", EntryPoint = "ClosePrinter", SetLastError = true)]
        private static extern bool ClosePrinter(IntPtr hPrinter);

        [DllImport("winspool.drv", EntryPoint = "StartDocPrinterW", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool StartDocPrinter(IntPtr hPrinter, int level, ref DocInfoA di);

        [DllImport("winspool.drv", EntryPoint = "EndDocPrinter", SetLastError = true)]
        private static extern bool EndDocPrinter(IntPtr hPrinter);

        [DllImport("winspool.drv", EntryPoint = "StartPagePrinter", SetLastError = true)]
        private static extern bool StartPagePrinter(IntPtr hPrinter);

        [DllImport("winspool.drv", EntryPoint = "EndPagePrinter", SetLastError = true)]
        private static extern bool EndPagePrinter(IntPtr hPrinter);

        [DllImport("winspool.drv", EntryPoint = "WritePrinter", SetLastError = true)]
        private static extern bool WritePrinter(IntPtr hPrinter, IntPtr pBytes, int count, out int written);

        /// <summary>True when every byte reached the queue. Never throws.</summary>
        public static bool TrySend(string printerName, byte[] bytes, out string error)
        {
            error = null;
            if (string.IsNullOrWhiteSpace(printerName)) { error = "printer name is empty"; return false; }
            if (bytes == null || bytes.Length == 0) { error = "nothing to send"; return false; }

            var h = IntPtr.Zero;
            var docName = IntPtr.Zero;
            var dataType = IntPtr.Zero;
            var buffer = IntPtr.Zero;
            var docOpen = false;
            try
            {
                if (!OpenPrinter(printerName, out h, IntPtr.Zero))
                {
                    error = "OpenPrinter " + Marshal.GetLastWin32Error();
                    return false;
                }
                docName = Marshal.StringToHGlobalUni("Delwaqty drawer");
                dataType = Marshal.StringToHGlobalUni("RAW");
                var di = new DocInfoA { pDocName = docName, pOutputFile = IntPtr.Zero, pDataType = dataType };
                if (!StartDocPrinter(h, 1, ref di))
                {
                    error = "StartDocPrinter " + Marshal.GetLastWin32Error();
                    return false;
                }
                docOpen = true;
                if (!StartPagePrinter(h))
                {
                    error = "StartPagePrinter " + Marshal.GetLastWin32Error();
                    return false;
                }
                buffer = Marshal.AllocCoTaskMem(bytes.Length);
                Marshal.Copy(bytes, 0, buffer, bytes.Length);
                int written;
                if (!WritePrinter(h, buffer, bytes.Length, out written) || written != bytes.Length)
                {
                    error = "WritePrinter " + Marshal.GetLastWin32Error();
                    return false;
                }
                EndPagePrinter(h);
                // EndDocPrinter submits the spool document. Its answer is the only
                // proof the pulse left the queue, so a failure here is a failure.
                if (!EndDocPrinter(h))
                {
                    error = "EndDocPrinter " + Marshal.GetLastWin32Error();
                    return false;
                }
                docOpen = false;
                return true;
            }
            catch (Exception ex)
            {
                error = ex.Message;
                return false;
            }
            finally
            {
                if (docOpen) { try { EndDocPrinter(h); } catch { } }
                if (h != IntPtr.Zero) ClosePrinter(h);
                if (docName != IntPtr.Zero) Marshal.FreeHGlobal(docName);
                if (dataType != IntPtr.Zero) Marshal.FreeHGlobal(dataType);
                if (buffer != IntPtr.Zero) Marshal.FreeCoTaskMem(buffer);
            }
        }
    }
}
