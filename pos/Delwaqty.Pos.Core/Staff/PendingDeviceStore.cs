using System;
using System.IO;
using System.Text;
using Delwaqty.Pos.Core.Protection;

namespace Delwaqty.Pos.Core.Staff
{
    /// <summary>
    /// The credential a shop registered with no network holds until it is claimed
    /// (cashier_enrol_pending_device, 1083). It is shown once by the server and never again,
    /// so losing it means enrolling again; it is also the proof that this device is the one
    /// that collected the queue, so it is a secret and is sealed like one.
    /// </summary>
    public sealed class PendingDevice
    {
        public string PendingId;
        public string Secret;
        public string LocalShopId;
        /// <summary>The account that enrolled it. A record is never adopted by another.</summary>
        public string UserId;
        /// <summary>When the server will refuse it. The claim is what honours this, not the till.</summary>
        public DateTimeOffset ExpiresAtUtc;
    }

    /// <summary>
    /// Stores that credential sealed with the same protector the device key and the session
    /// credential use, so there is one protection story rather than three.
    ///
    /// Two things it does NOT do, both deliberate:
    ///
    ///   * it does not decide whether a credential is still valid. Expiry belongs to the
    ///     claim (1084), which refuses an expired row; a till that dropped the record on
    ///     expiry would have nothing to retry with the moment the shop's connection came
    ///     back inside the window;
    ///   * it does not treat an unreadable file as an absent one. "There is no credential"
    ///     and "there is one and it will not open" lead to different actions - enrol again
    ///     versus stop and say so - and collapsing them is how a till quietly re-enrols over
    ///     a credential the claim is still expecting.
    /// </summary>
    public static class PendingDeviceStore
    {
        private const string Prefix = "DP3:";

        /// <summary>File name inside the account's data folder.</summary>
        public const string FileName = "pending-device.seal";

        public static string PathFor(string dataDir)
        {
            return string.IsNullOrWhiteSpace(dataDir) ? null : Path.Combine(dataDir, FileName);
        }

        public static void Save(string path, PendingDevice device, ILocalProtector protector)
        {
            if (path == null) throw new InvalidOperationException("no data folder");
            if (device == null) throw new ArgumentNullException(nameof(device));
            if (string.IsNullOrEmpty(device.PendingId) || string.IsNullOrEmpty(device.Secret))
                throw new ArgumentException("pending id and secret are required");
            if (protector == null) throw new ArgumentNullException(nameof(protector));

            var payload = string.Join("\n", new[]
            {
                device.PendingId,
                device.Secret,
                device.LocalShopId ?? "",
                device.UserId ?? "",
                device.ExpiresAtUtc.ToUniversalTime().ToString("O"),
            });
            var blob = protector.Protect(Encoding.UTF8.GetBytes(payload));
            var dir = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            // tmp, read back, then replace: a crash mid-write must not leave a torn file that
            // reads as "no credential" and sends the till to enrol a second one.
            var tmp = path + ".tmp";
            File.WriteAllText(tmp, Prefix + Convert.ToBase64String(blob), Encoding.UTF8);
            try
            {
                PendingDevice check;
                bool broken;
                check = TryLoad(tmp, null, protector, out broken);
                if (broken || check == null)
                    throw new InvalidOperationException("the sealed credential did not read back");
                if (File.Exists(path)) File.Replace(tmp, path, path + ".bak", true);
                else File.Move(tmp, path);
            }
            catch (Exception)
            {
                try { if (File.Exists(tmp)) File.Delete(tmp); } catch (IOException) { }
                throw;
            }
        }

        /// <summary>
        /// The credential for this account, or null. <paramref name="unreadable"/> is true when
        /// a file is present and cannot be opened or does not parse - which is NOT the same as
        /// there being none, and the caller has to be able to tell.
        /// </summary>
        public static PendingDevice TryLoad(string path, string userId, ILocalProtector protector, out bool unreadable)
        {
            unreadable = false;
            if (string.IsNullOrWhiteSpace(path) || !File.Exists(path)) return null;
            try
            {
                var text = (File.ReadAllText(path) ?? "").Trim();
                if (!text.StartsWith(Prefix, StringComparison.Ordinal)) { unreadable = true; return null; }
                var plain = Encoding.UTF8.GetString(protector.Unprotect(Convert.FromBase64String(text.Substring(Prefix.Length))));
                var parts = plain.Split(new[] { '\n' }, 5);
                if (parts.Length < 5 || parts[0].Length == 0 || parts[1].Length == 0) { unreadable = true; return null; }
                DateTimeOffset expires;
                if (!DateTimeOffset.TryParse(parts[4], out expires)) { unreadable = true; return null; }
                var device = new PendingDevice
                {
                    PendingId = parts[0],
                    Secret = parts[1],
                    LocalShopId = parts[2].Length == 0 ? null : parts[2],
                    UserId = parts[3].Length == 0 ? null : parts[3],
                    ExpiresAtUtc = expires,
                };
                // Another account's record is not this account's: it is absent, not broken.
                if (userId != null && !string.Equals(device.UserId, userId, StringComparison.Ordinal)) return null;
                return device;
            }
            catch (Exception)
            {
                unreadable = true;
                return null;
            }
        }

        public static void Clear(string path)
        {
            try
            {
                if (path != null && File.Exists(path)) File.Delete(path);
            }
            catch (IOException)
            {
            }
        }
    }
}
