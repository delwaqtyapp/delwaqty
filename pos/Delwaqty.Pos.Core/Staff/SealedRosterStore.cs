using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.Json;
using Delwaqty.Pos.Core.Protection;

namespace Delwaqty.Pos.Core.Staff
{
    public enum RosterLoadStatus
    {
        /// <summary>No file. On a till that has never been online this is normal.</summary>
        Absent = 0,
        /// <summary>A file is there and will not be trusted. Never a silent empty roster.</summary>
        Rejected = 1,
        Loaded = 2
    }

    public sealed class RosterLoadResult
    {
        public RosterLoadStatus Status { get; set; }
        /// <summary>Why a rejected file was rejected, in words a support call can use.</summary>
        public string Reason { get; set; }
        public List<OfflineStaffCredential> Roster { get; set; }

        public static RosterLoadResult None() => new RosterLoadResult { Status = RosterLoadStatus.Absent, Roster = new List<OfflineStaffCredential>() };
        public static RosterLoadResult No(string reason) => new RosterLoadResult { Status = RosterLoadStatus.Rejected, Reason = reason, Roster = new List<OfflineStaffCredential>() };
    }

    /// <summary>
    /// The offline roster, sealed and MAC'd.
    ///
    /// The file is encrypt-then-MAC: the payload is protected first, and the MAC covers the
    /// bytes of the sealed blob exactly as they are stored. That order is deliberate. It means
    /// verification happens before any unprotect work on a tampered file, and it means the MAC
    /// covers the bytes that are actually on disk rather than a re-derivation of them.
    ///
    /// Read path, in this order and no other: verify the stored bytes against the MAC; only
    /// then unseal; only then deserialize. A file that verifies but will not deserialize is
    /// REJECTED, not accepted with an empty roster - "verified" and "usable" are different
    /// questions and collapsing them is how a till ends up with no staff and no error.
    ///
    /// What the MAC buys, exactly: substituting a roster also requires finding and unprotecting
    /// the device credential. What it does not buy: integrity against a process running as this
    /// Windows user, because the credential and the roster sit in the same DPAPI scope. It is a
    /// raised bar, not an integrity boundary.
    /// </summary>
    public sealed class SealedRosterStore
    {
        public const string Header = "DELWQ-ROSTER-SEALED-v1";
        private const string LegacyPrefix = "DELWQ-STAFF-v1:";   // OfflineStaffStore's envelope

        private static readonly object Gate = new object();

        private readonly string _path;
        private readonly ILocalProtector _protector;
        private readonly Func<string> _deviceSecret;

        public SealedRosterStore(string path, ILocalProtector protector, Func<string> deviceSecret)
        {
            _path = path;
            _protector = protector;
            _deviceSecret = deviceSecret;
        }

        public static string PathFor(string dataDir)
        {
            return string.IsNullOrWhiteSpace(dataDir) ? null : Path.Combine(dataDir, "offline-roster.sealed");
        }

        /// <summary>
        /// The envelope is line-based ASCII so that "the bytes as stored" is a stable, human
        /// inspectable thing rather than a serializer's opinion.
        /// </summary>
        public void Save(string merchantId, string deviceId, long rosterEpoch, List<OfflineStaffCredential> roster)
        {
            if (_path == null) throw new InvalidOperationException("no data folder");
            var secret = _deviceSecret == null ? null : _deviceSecret();
            if (string.IsNullOrEmpty(secret)) throw new InvalidOperationException("no device credential to key the roster MAC");

            lock (Gate)
            {
                var json = JsonSerializer.Serialize(roster ?? new List<OfflineStaffCredential>(), OfflineStaffJson.Options);
                var blob = Convert.ToBase64String(_protector.Protect(Encoding.UTF8.GetBytes(json)));
                var mac = VerifierMac.Compute(secret, merchantId, deviceId, rosterEpoch, Encoding.ASCII.GetBytes(blob));

                var text = Header + "\n" +
                           (merchantId ?? "") + "\n" +
                           (deviceId ?? "") + "\n" +
                           rosterEpoch.ToString(CultureInfo.InvariantCulture) + "\n" +
                           mac + "\n" +
                           blob + "\n";

                var dir = Path.GetDirectoryName(_path);
                if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
                var tmp = _path + ".tmp";
                var backup = _path + ".bak";
                File.WriteAllText(tmp, text, Encoding.UTF8);
                try
                {
                    // Read the replacement back and verify it the same way Load will, before the
                    // live file is touched. A store that cannot be read back is not a store.
                    var check = ReadAndVerify(tmp, secret);
                    if (check.Status != RosterLoadStatus.Loaded) throw new InvalidDataException("roster replacement did not verify: " + check.Reason);
                    if (File.Exists(_path)) File.Replace(tmp, _path, backup, true);
                    else File.Move(tmp, _path);
                }
                catch
                {
                    try { if (File.Exists(tmp)) File.Delete(tmp); } catch { /* the live file is what matters */ }
                    throw;
                }
            }
        }

        public RosterLoadResult Load()
        {
            if (_path == null || _protector == null || !File.Exists(_path)) return RosterLoadResult.None();
            var secret = _deviceSecret == null ? null : _deviceSecret();
            if (string.IsNullOrEmpty(secret)) return RosterLoadResult.No("no device credential to verify the roster MAC");
            return ReadAndVerify(_path, secret);
        }

        private RosterLoadResult ReadAndVerify(string path, string secret)
        {
            string[] lines;
            try
            {
                lines = File.ReadAllText(path, Encoding.UTF8).Replace("\r\n", "\n").Split('\n');
            }
            catch (IOException e)
            {
                return RosterLoadResult.No("roster file could not be read: " + e.Message);
            }
            if (lines.Length < 6 || !string.Equals(lines[0], Header, StringComparison.Ordinal))
                return RosterLoadResult.No("roster file is not in the sealed format");

            var merchantId = lines[1];
            var deviceId = lines[2];
            if (!long.TryParse(lines[3], NumberStyles.Integer, CultureInfo.InvariantCulture, out var epoch))
                return RosterLoadResult.No("roster file has no readable epoch");
            var mac = lines[4];
            var blob = lines[5];

            // 1. Verify the stored bytes. Nothing else has happened yet.
            if (!VerifierMac.Verify(secret, merchantId, deviceId, epoch, Encoding.ASCII.GetBytes(blob), mac))
                return RosterLoadResult.No("roster MAC does not verify: the file was changed, or it belongs to another device");

            // 2. Only now unseal.
            byte[] plain;
            try
            {
                plain = _protector.Unprotect(Convert.FromBase64String(blob));
            }
            catch (Exception e)
            {
                return RosterLoadResult.No("roster verified but would not unseal: " + e.GetType().Name);
            }

            // 3. Only now deserialize - and a payload that will not parse is a refusal, not an
            //    empty roster with a clean bill of health.
            List<OfflineStaffCredential> roster;
            try
            {
                roster = JsonSerializer.Deserialize<List<OfflineStaffCredential>>(Encoding.UTF8.GetString(plain), OfflineStaffJson.Options);
            }
            catch (Exception e)
            {
                return RosterLoadResult.No("roster verified and unsealed but would not deserialize: " + e.GetType().Name);
            }
            if (roster == null) return RosterLoadResult.No("roster verified and unsealed but deserialized to nothing");

            return new RosterLoadResult { Status = RosterLoadStatus.Loaded, Roster = roster };
        }

        /// <summary>
        /// One-time migration off the plain (sealed but un-MAC'd) file an existing install
        /// already has. The legacy file is left where it is: if this migration is wrong, the
        /// old data is still on disk, and a till with no roster is worse than a till with two.
        /// </summary>
        public RosterLoadResult LoadOrMigrateFromLegacy(string legacyPath, string merchantId, string deviceId, long rosterEpoch, out bool migrated)
        {
            migrated = false;
            var sealedResult = Load();
            if (sealedResult.Status == RosterLoadStatus.Loaded || sealedResult.Status == RosterLoadStatus.Rejected) return sealedResult;
            if (string.IsNullOrWhiteSpace(legacyPath) || !File.Exists(legacyPath)) return sealedResult;

            List<OfflineStaffCredential> legacy;
            try
            {
                legacy = new OfflineStaffStore(legacyPath, _protector).Load();
            }
            catch (Exception e)
            {
                return RosterLoadResult.No("existing staff file could not be read for migration: " + e.GetType().Name);
            }
            Save(merchantId, deviceId, rosterEpoch, legacy);
            migrated = true;
            return Load();
        }
    }
}
