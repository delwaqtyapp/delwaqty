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

    /// <summary>
    /// Which files are on this PC and which one the till is using. A named state, not an
    /// implicit preference: a till that half-migrated and reports nothing looks identical to
    /// a clean one from outside, and the person standing at it is the only one who can send
    /// the file to support.
    /// </summary>
    public enum RosterFilesState
    {
        /// <summary>Neither file. A till that has never had a roster.</summary>
        NoFiles = 0,
        /// <summary>Only the sealed roster. The clean state.</summary>
        SealedOnly = 1,
        /// <summary>Only the old plain file. It will be migrated on this read.</summary>
        LegacyOnly = 2,
        /// <summary>Migrated by this read. The old file is still there on purpose.</summary>
        Migrated = 3,
        /// <summary>Both files, and the sealed one is what the till trusts. The old file is left in place.</summary>
        BothFilesPresent = 4,
        /// <summary>A sealed roster is there and will not verify. The old file is NOT used instead.</summary>
        SealedRejected = 5,
        /// <summary>Only the old plain file, and it will not open either.</summary>
        LegacyUnreadable = 6
    }

    public sealed class RosterLoadResult
    {
        public RosterLoadStatus Status { get; set; }
        public RosterFilesState FilesState { get; set; }
        /// <summary>Why a rejected file was rejected, in words a support call can use.</summary>
        public string Reason { get; set; }
        public List<OfflineStaffCredential> Roster { get; set; }

        public static RosterLoadResult None() => new RosterLoadResult { Status = RosterLoadStatus.Absent, FilesState = RosterFilesState.NoFiles, Roster = new List<OfflineStaffCredential>() };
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
        /// Read the roster, migrating the old plain file the first time, and say which state
        /// the files on this PC are in.
        ///
        /// The rules, each of which is a decision rather than an implementation detail:
        ///   * a sealed roster that verifies wins, whether or not the old file is still there,
        ///     and the old file is left in place - if this migration is ever wrong, the data
        ///     is still on disk;
        ///   * a sealed roster that does NOT verify is a refusal, never a fall back to the
        ///     old plain file: falling back would let anyone who can edit the plain file
        ///     bypass the MAC by breaking the sealed one;
        ///   * running this twice changes nothing the second time. The second call reports
        ///     BothFilesPresent, which is the truth, rather than migrating again.
        /// </summary>
        public RosterLoadResult LoadOrMigrateFromLegacy(string legacyPath, string merchantId, string deviceId, long rosterEpoch)
        {
            var sealedResult = Load();
            var legacyExists = !string.IsNullOrWhiteSpace(legacyPath) && File.Exists(legacyPath);

            if (sealedResult.Status == RosterLoadStatus.Loaded)
            {
                sealedResult.FilesState = legacyExists ? RosterFilesState.BothFilesPresent : RosterFilesState.SealedOnly;
                return sealedResult;
            }
            if (sealedResult.Status == RosterLoadStatus.Rejected)
            {
                // Deliberately not falling back: a broken sealed file is a refusal.
                sealedResult.FilesState = RosterFilesState.SealedRejected;
                return sealedResult;
            }
            if (!legacyExists)
            {
                sealedResult.FilesState = RosterFilesState.NoFiles;
                return sealedResult;
            }

            List<OfflineStaffCredential> legacy;
            try
            {
                legacy = new OfflineStaffStore(legacyPath, _protector).Load();
            }
            catch (Exception e)
            {
                var bad = RosterLoadResult.No("existing staff file could not be read for migration: " + e.GetType().Name);
                bad.FilesState = RosterFilesState.LegacyUnreadable;
                return bad;
            }

            var secret = _deviceSecret == null ? null : _deviceSecret();
            if (string.IsNullOrEmpty(secret))
            {
                var noKey = RosterLoadResult.No("no device credential to key the roster MAC: the old file is still in place and unread");
                noKey.FilesState = RosterFilesState.LegacyOnly;
                return noKey;
            }

            Save(merchantId, deviceId, rosterEpoch, legacy);
            var after = Load();
            after.FilesState = after.Status == RosterLoadStatus.Loaded ? RosterFilesState.Migrated : RosterFilesState.LegacyOnly;
            return after;
        }

        /// <summary>
        /// The sentence a person at the till can act on, for each state. Null where there is
        /// nothing to say: a clean till needs no banner.
        /// </summary>
        public static string DescribeForOperator(RosterFilesState state)
        {
            switch (state)
            {
                case RosterFilesState.SealedOnly: return null;
                case RosterFilesState.NoFiles: return null;
                case RosterFilesState.BothFilesPresent:
                    return "ملف الموظفين القديم ما زال موجودا بجانب الملف المؤمن. البرنامج يستخدم المؤمن، ولا تحذف أي منهما وأرسل الاثنين للدعم.";
                case RosterFilesState.Migrated:
                    return "تم تحويل ملف الموظفين إلى الصيغة المؤمنة. الملف القديم محفوظ بجانبه.";
                case RosterFilesState.LegacyOnly:
                    return "ملف الموظفين القديم لم يتحول بعد. البرنامج يعمل عليه مؤقتا، وأرسله للدعم.";
                case RosterFilesState.SealedRejected:
                    return "ملف الموظفين المؤمن موجود لكنه لا يتحقق، ولن يستخدم البرنامج الملف القديم بدلا منه. أوقف العمل بالوردية الورقية وأرسل الملفين للدعم.";
                case RosterFilesState.LegacyUnreadable:
                    return "ملف الموظفين لا يمكن قراءته. أرسله للدعم قبل تسجيل أي موظف من جديد.";
                default: return null;
            }
        }
    }
}
