using System;
using System.IO;
using System.Text;
using Delwaqty.Pos.Core.Protection;

namespace Delwaqty.Pos.Core.Staff
{
    /// <summary>
    /// The till's server-issued device id and secret (cashier_register_device shows the
    /// secret once). Sealed like the account refresh token: only this Windows user on
    /// this PC can read it back. Staff calls need it; the owner path does not.
    /// </summary>
    public sealed class DeviceCredential
    {
        public string DeviceId;
        public string Secret;
        /// <summary>
        /// The name the owner gave this till at registration ("كاشير 1"). The receipt
        /// prints it, so it is kept beside the secret. Null on a credential written
        /// before the name was stored: old files still load.
        /// </summary>
        public string Name;
    }

    public static class DeviceCredentialStore
    {
        private const string Prefix = "DP2:";

        public static void Save(string path, DeviceCredential cred, ILocalProtector protector)
        {
            var payload = cred.DeviceId + "\n" + cred.Secret + "\n" + (cred.Name ?? "");
            // tmp + rename: a crash mid-write must not leave a torn file that silently
            // kills staff sign-in until the till is registered again.
            var tmp = path + ".tmp";
            File.WriteAllText(tmp, Prefix + Convert.ToBase64String(protector.Protect(Encoding.UTF8.GetBytes(payload))));
            if (File.Exists(path)) File.Delete(path);
            File.Move(tmp, path);
        }

        public static DeviceCredential TryLoad(string path, ILocalProtector protector)
        {
            try
            {
                if (!File.Exists(path)) return null;
                var text = (File.ReadAllText(path) ?? "").Trim();
                if (!text.StartsWith(Prefix, StringComparison.Ordinal)) return null;
                var plain = Encoding.UTF8.GetString(protector.Unprotect(Convert.FromBase64String(text.Substring(Prefix.Length))));
                // id \n secret \n name: the name line is optional, so a credential
                // written before the receipt work still loads.
                var parts = plain.Split(new[] { '\n' }, 3);
                if (parts.Length < 2 || parts[0].Length == 0 || parts[1].Length == 0) return null;
                return new DeviceCredential
                {
                    DeviceId = parts[0],
                    Secret = parts[1],
                    Name = parts.Length > 2 && parts[2].Trim().Length > 0 ? parts[2].Trim() : null,
                };
            }
            catch { return null; }
        }

        public static void Clear(string path)
        {
            try { if (File.Exists(path)) File.Delete(path); } catch (IOException) { }
        }
    }
}
