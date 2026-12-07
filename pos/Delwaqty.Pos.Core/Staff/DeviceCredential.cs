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

        /// <summary>
        /// Read the credential, and say WHY there is none.
        ///
        /// <paramref name="unreadable"/> is the difference between "this till has never been
        /// registered" and "this till has a credential and I cannot open it", and the two call
        /// for opposite behaviour. Absent means enrol: nothing is lost by registering. Unreadable
        /// means STOP: the secret in that file is the only proof the server has that this till is
        /// this device, and enrolling a new one throws it away - the old row stays at the shop,
        /// counted against the plan, and the till that owned it can never prove itself again.
        ///
        /// Collapsing the two into one null is what makes a till re-register itself over a
        /// locked profile, a half-written file or a machine-bound DPAPI blob that was copied
        /// here from another PC.
        /// </summary>
        public static DeviceCredential Load(string path, ILocalProtector protector, out bool unreadable)
        {
            unreadable = false;
            if (!File.Exists(path)) return null;
            try
            {
                var text = (File.ReadAllText(path) ?? "").Trim();
                if (!text.StartsWith(Prefix, StringComparison.Ordinal))
                {
                    unreadable = true;
                    return null;
                }
                var plain = Encoding.UTF8.GetString(protector.Unprotect(Convert.FromBase64String(text.Substring(Prefix.Length))));
                // id \n secret \n name: the name line is optional, so a credential
                // written before the receipt work still loads.
                var parts = plain.Split(new[] { '\n' }, 3);
                if (parts.Length < 2 || parts[0].Length == 0 || parts[1].Length == 0)
                {
                    unreadable = true;
                    return null;
                }
                return new DeviceCredential
                {
                    DeviceId = parts[0],
                    Secret = parts[1],
                    Name = parts.Length > 2 && parts[2].Trim().Length > 0 ? parts[2].Trim() : null,
                };
            }
            catch
            {
                unreadable = true;
                return null;
            }
        }

        public static void Clear(string path)
        {
            try { if (File.Exists(path)) File.Delete(path); } catch (IOException) { }
        }
    }
}
