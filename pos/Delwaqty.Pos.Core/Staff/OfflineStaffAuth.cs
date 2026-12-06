using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Delwaqty.Pos.Core.Protection;

namespace Delwaqty.Pos.Core.Staff
{
    /// <summary>
    /// One staff member's password, kept so the till can sign someone in with no network.
    ///
    /// What is stored is a verifier, never the password and never anything reversible to
    /// it: PBKDF2-SHA256 over a per-person random salt, and the whole file sealed with the
    /// same DPAPI path DeviceCredential already uses. A copy of the folder on another PC,
    /// or under another Windows user, does not open.
    ///
    /// The honest limit, the same one LocalProtector documents: any process running as this
    /// Windows user can unprotect the file and attack the verifiers offline. A slow hash
    /// makes that expensive, not impossible. The device license remains the real defence
    /// against cloning a till.
    /// </summary>
    public sealed class OfflineStaffCredential
    {
        public string StaffId;
        public string Username;
        public string Salt;        // base64
        public string Hash;        // base64
        public int Iterations;
        public string UpdatedAt;   // ISO-8601 UTC
    }

    /// <summary>
    /// Who signed in with no network. There is no server token here and there is no
    /// pretending otherwise: this is the roster member the cached roster already knows,
    /// with the flags the server last gave him.
    /// </summary>
    public sealed class OfflineStaffSession
    {
        public StaffMember Member;
        public string StaffId { get { return Member == null ? null : Member.Id; } }
        public string Username { get { return Member == null ? null : Member.Username; } }
        public bool Offline { get { return true; } }
        public DateTimeOffset SignedInAtUtc;

        /// <summary>Same question the online path asks of the roster, so a caller does not
        /// have to know which path it is on.</summary>
        public bool Can(string flag) { return Member != null && Member.Can(flag); }
    }

    public enum OfflineSignInOutcome
    {
        Ok = 0,
        /// <summary>No verifier for that username: nobody has signed in on this PC yet, or the
        /// account was removed. The caller must not say which.</summary>
        NoVerifier = 1,
        /// <summary>Wrong password. Same answer as NoVerifier to the person at the counter.</summary>
        WrongPassword = 2,
        /// <summary>The roster does not know this person, or knows them as inactive.</summary>
        NotOnRoster = 3,
        /// <summary>The sealed store is missing or unreadable on this PC.</summary>
        StoreUnavailable = 4,
    }

    public sealed class OfflineSignInResult
    {
        public OfflineSignInOutcome Outcome;
        public OfflineStaffSession Session;
        public bool Ok { get { return Outcome == OfflineSignInOutcome.Ok && Session != null; } }
    }

    /// <summary>
    /// The verifier store: one sealed file in the till's data folder.
    ///
    /// Writes are tmp + rename, the same reason DeviceCredential does it - a crash mid-write
    /// must not leave a torn file that silently makes every staff password wrong until the
    /// till is set up again.
    /// </summary>
    public sealed class OfflineStaffStore
    {
        public const string FileName = "staff-offline.json";
        private const string Prefix = "DP2:";
        private const int DefaultIterations = 210000;   // OWASP 2023 floor for PBKDF2-SHA256
        private const int SaltBytes = 16;
        private const int HashBytes = 32;

        private readonly string _path;
        private readonly ILocalProtector _protector;

        public OfflineStaffStore(string path, ILocalProtector protector)
        {
            _path = path;
            _protector = protector;
        }

        public static string PathFor(string dataDir)
        {
            return string.IsNullOrWhiteSpace(dataDir) ? null : Path.Combine(dataDir, FileName);
        }

        public List<OfflineStaffCredential> Load()
        {
            var list = new List<OfflineStaffCredential>();
            if (_path == null || _protector == null || !File.Exists(_path)) return list;
            var raw = File.ReadAllText(_path, Encoding.UTF8);
            if (string.IsNullOrWhiteSpace(raw)) return list;
            if (!raw.StartsWith(Prefix, StringComparison.Ordinal))
                throw new InvalidDataException("staff verifier file is not sealed");
            var plain = _protector.Unprotect(Convert.FromBase64String(raw.Substring(Prefix.Length)));
            var parsed = JsonSerializer.Deserialize<List<OfflineStaffCredential>>(Encoding.UTF8.GetString(plain));
            return parsed ?? list;
        }

        public void Save(List<OfflineStaffCredential> credentials)
        {
            if (_path == null) throw new InvalidOperationException("no data folder");
            var json = JsonSerializer.Serialize(credentials ?? new List<OfflineStaffCredential>());
            var blob = _protector.Protect(Encoding.UTF8.GetBytes(json));
            var dir = Path.GetDirectoryName(_path);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            var tmp = _path + ".tmp";
            File.WriteAllText(tmp, Prefix + Convert.ToBase64String(blob), Encoding.UTF8);
            if (File.Exists(_path)) File.Delete(_path);
            File.Move(tmp, _path);
        }

        /// <summary>Set or replace one person's password. Called on first successful online
        /// sign-in, and by the owner's offline reset.</summary>
        public void SetPassword(string staffId, string username, string password, DateTimeOffset nowUtc)
        {
            if (string.IsNullOrWhiteSpace(staffId)) throw new ArgumentException("staffId required");
            if (string.IsNullOrEmpty(password)) throw new ArgumentException("password required");
            var list = Load();
            list.RemoveAll(c => string.Equals(c.StaffId, staffId, StringComparison.Ordinal));
            list.Add(Make(staffId, username, password, nowUtc));
            Save(list);
        }

        public bool Remove(string staffId)
        {
            var list = Load();
            var removed = list.RemoveAll(c => string.Equals(c.StaffId, staffId, StringComparison.Ordinal)) > 0;
            if (removed) Save(list);
            return removed;
        }

        public bool Has(string staffId)
        {
            return Load().Exists(c => string.Equals(c.StaffId, staffId, StringComparison.Ordinal));
        }

        private static OfflineStaffCredential Make(string staffId, string username, string password, DateTimeOffset nowUtc)
        {
            var salt = new byte[SaltBytes];
            using (var rng = RandomNumberGenerator.Create()) rng.GetBytes(salt);
            return new OfflineStaffCredential
            {
                StaffId = staffId,
                Username = username,
                Salt = Convert.ToBase64String(salt),
                Hash = Convert.ToBase64String(Derive(password, salt, DefaultIterations)),
                Iterations = DefaultIterations,
                UpdatedAt = nowUtc.UtcDateTime.ToString("o", CultureInfo.InvariantCulture),
            };
        }

        private static byte[] Derive(string password, byte[] salt, int iterations)
        {
            using (var kdf = new Rfc2898DeriveBytes(password, salt, iterations, HashAlgorithmName.SHA256))
            {
                return kdf.GetBytes(HashBytes);
            }
        }

        /// <summary>Constant-time comparison: a verifier check that answers faster for a
        /// wrong first byte is a verifier that can be walked one byte at a time.</summary>
        internal static bool FixedTimeEquals(byte[] a, byte[] b)
        {
            if (a == null || b == null || a.Length != b.Length) return false;
            var diff = 0;
            for (var i = 0; i < a.Length; i++) diff |= a[i] ^ b[i];
            return diff == 0;
        }

        internal static bool Verify(OfflineStaffCredential credential, string password)
        {
            if (credential == null || string.IsNullOrEmpty(password)) return false;
            byte[] salt, expected;
            try
            {
                salt = Convert.FromBase64String(credential.Salt ?? "");
                expected = Convert.FromBase64String(credential.Hash ?? "");
            }
            catch (FormatException) { return false; }
            var iterations = credential.Iterations > 0 ? credential.Iterations : DefaultIterations;
            return FixedTimeEquals(Derive(password, salt, iterations), expected);
        }
    }

    /// <summary>
    /// Sign-in with no network.
    ///
    /// The online path asks the server and gets tokens. This one asks the device and gets
    /// the roster member: the till already caches who works here and what they may do, and
    /// the only thing missing was something to check the password against. That is the
    /// verifier above.
    ///
    /// Nothing here is an authorization upgrade. A person who cannot sign in online because
    /// they were deactivated is refused here too, by the roster, not by the verifier.
    /// </summary>
    public sealed class OfflineStaffSignIn
    {
        private readonly Func<StaffRoster> _roster;
        private readonly OfflineStaffStore _store;

        public OfflineStaffSignIn(Func<StaffRoster> roster, OfflineStaffStore store)
        {
            _roster = roster;
            _store = store;
        }

        public OfflineSignInResult SignIn(string username, string password, DateTimeOffset nowUtc)
        {
            var roster = _roster == null ? null : _roster();
            var member = roster == null ? null : roster.FindByUsername(username);
            if (member == null || !member.CanSignIn)
                return new OfflineSignInResult { Outcome = OfflineSignInOutcome.NotOnRoster };

            List<OfflineStaffCredential> credentials;
            try { credentials = _store.Load(); }
            catch (Exception) { return new OfflineSignInResult { Outcome = OfflineSignInOutcome.StoreUnavailable }; }

            var credential = credentials.Find(c => string.Equals(c.StaffId, member.Id, StringComparison.Ordinal));
            // No verifier and a wrong password give the same answer to the counter, on purpose:
            // "this person has never signed in on this PC" is information about the shop, not
            // about the person typing.
            if (credential == null) return new OfflineSignInResult { Outcome = OfflineSignInOutcome.NoVerifier };
            if (!OfflineStaffStore.Verify(credential, password))
                return new OfflineSignInResult { Outcome = OfflineSignInOutcome.WrongPassword };

            return new OfflineSignInResult
            {
                Outcome = OfflineSignInOutcome.Ok,
                Session = new OfflineStaffSession { Member = member, SignedInAtUtc = nowUtc },
            };
        }
    }

    /// <summary>
    /// The trail the owner's offline password reset leaves.
    ///
    /// A reset with no internet is a local write to the sealed store, so without this there
    /// is no record anywhere that it happened. Every reset is appended here with who did it
    /// and when, and the rows go up with the next sync.
    /// </summary>
    public sealed class OfflineStaffAudit
    {
        public const string FileName = "staff-offline-audit.log";

        public sealed class Entry
        {
            public string At;            // ISO-8601 UTC
            public string ActorStaffId;  // who performed the reset
            public string ActorUsername;
            public string SubjectStaffId; // whose password was reset
            public string SubjectUsername;
            public string Kind;          // reset | set | remove
            /// <summary>False until the row has been accepted by the server.</summary>
            public bool Synced;
        }

        private readonly string _path;

        public OfflineStaffAudit(string path) { _path = path; }

        public static string PathFor(string dataDir)
        {
            return string.IsNullOrWhiteSpace(dataDir) ? null : Path.Combine(dataDir, FileName);
        }

        public void Append(Entry entry)
        {
            if (_path == null || entry == null) return;
            var dir = Path.GetDirectoryName(_path);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            File.AppendAllText(_path, JsonSerializer.Serialize(entry) + "\n", Encoding.UTF8);
        }

        public List<Entry> Unsynced()
        {
            var list = new List<Entry>();
            if (_path == null || !File.Exists(_path)) return list;
            foreach (var line in File.ReadAllLines(_path, Encoding.UTF8))
            {
                if (string.IsNullOrWhiteSpace(line)) continue;
                Entry e;
                try { e = JsonSerializer.Deserialize<Entry>(line); }
                catch (JsonException) { continue; }   // a torn last line must not hide the rest
                if (e != null && !e.Synced) list.Add(e);
            }
            return list;
        }
    }
}
