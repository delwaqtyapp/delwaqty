using System;
using System.IO;
using System.Text;

namespace Delwaqty.Pos.Core.Drawer
{
    /// <summary>
    /// A line per drawer event in the data dir: every automatic open, every
    /// manual "no sale" open with its reason, and every failure. A manual open is
    /// cash-drawer access with no sale behind it, so it must leave a trace the
    /// owner can read. Never throws: a log failure must not stop a sale.
    /// </summary>
    public static class DrawerLog
    {
        public const string FileName = "drawer.log";
        public const int MaxBytes = 128 * 1024;

        /// <param name="kind">sale | no_sale</param>
        /// <param name="error">null when the pulse was sent</param>
        public static void Append(string dataDir, DateTimeOffset whenLocal, string kind, string reason, string error)
        {
            if (string.IsNullOrEmpty(dataDir)) return;
            try
            {
                var line = whenLocal.ToString("yyyy-MM-dd HH:mm:ss") + " | " + (kind ?? "-") +
                           " | " + (string.IsNullOrEmpty(error) ? "ok" : "fail") +
                           " | " + Clean(reason) +
                           (string.IsNullOrEmpty(error) ? "" : " | " + Clean(error)) + "\n";
                var path = Path.Combine(dataDir, FileName);
                if (File.Exists(path) && new FileInfo(path).Length > MaxBytes)
                {
                    var lines = File.ReadAllLines(path, Encoding.UTF8);
                    var keep = new string[lines.Length / 2];
                    Array.Copy(lines, lines.Length - keep.Length, keep, 0, keep.Length);
                    File.WriteAllText(path, string.Join("\n", keep) + (keep.Length > 0 ? "\n" : ""), new UTF8Encoding(false));
                }
                File.AppendAllText(path, line, new UTF8Encoding(false));
            }
            catch { /* diagnostics only */ }
        }

        private static string Clean(string s)
        {
            if (string.IsNullOrEmpty(s)) return "-";
            s = s.Replace('\n', ' ').Replace('\r', ' ');
            return s.Length <= 160 ? s : s.Substring(0, 160);
        }
    }
}
