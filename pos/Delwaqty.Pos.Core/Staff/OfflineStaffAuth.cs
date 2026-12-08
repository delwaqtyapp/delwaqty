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
    /// <summary>
    /// The one set of serializer options the staff files are written and read with.
    ///
    /// IncludeFields is not optional. Both records here are public FIELDS, and the default
    /// System.Text.Json options ignore fields: without this every credential is written as
    /// {} and every audit row as {}, which reads back as "no verifier for anybody" - a
    /// store that looks healthy and signs nobody in. The same options must be used on both
    /// sides, or a file written one way is unreadable the other.
    /// </summary>
    internal static class OfflineStaffJson
    {
        public static readonly JsonSerializerOptions Options =
            new JsonSerializerOptions { IncludeFields = true };
    }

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

        /// <summary>
        /// One writer at a time. SetPassword and Remove are both read-modify-write, and two
        /// of them overlapping lose one of the two results: a reset that never lands, or -
        /// worse - a verifier for a removed person coming back. Only this process writes the
        /// file, so an in-process lock is enough.
        /// </summary>
        private static readonly object Gate = new object();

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
            var parsed = JsonSerializer.Deserialize<List<OfflineStaffCredential>>(
                Encoding.UTF8.GetString(plain), OfflineStaffJson.Options);
            return parsed ?? list;
        }

        /// <summary>
        /// Write the store: replacement first, then swap. Never delete-then-write.
        ///
        /// The live file is the only copy of every verifier on this PC. Removing it before
        /// the replacement is in place means a crash, a full disk or a locked handle in
        /// between leaves no store at all, and every staff member loses offline sign-in
        /// until someone signs them in online again - in the morning, with no signal, which
        /// is the one moment this file exists for. So the order is fixed: write the
        /// replacement, open it and check it holds what was just written, and only then
        /// replace the live file. File.Replace also keeps the previous file as a backup. If
        /// the replacement cannot be verified it is thrown away and the live file is
        /// untouched, and the save fails loudly rather than quietly emptying the store.
        /// </summary>
        public void Save(List<OfflineStaffCredential> credentials)
        {
            if (_path == null) throw new InvalidOperationException("no data folder");
            var wanted = credentials ?? new List<OfflineStaffCredential>();
            lock (Gate)
            {
                var json = JsonSerializer.Serialize(wanted, OfflineStaffJson.Options);
                var blob = _protector.Protect(Encoding.UTF8.GetBytes(json));
                var dir = Path.GetDirectoryName(_path);
                if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
                var tmp = _path + ".tmp";
                var backup = _path + ".bak";
                File.WriteAllText(tmp, Prefix + Convert.ToBase64String(blob), Encoding.UTF8);
                try
                {
                    VerifyReplacement(tmp, wanted);
                    if (File.Exists(_path)) File.Replace(tmp, _path, backup, true);
                    else File.Move(tmp, _path);
                }
                catch
                {
                    TryDelete(tmp);
                    throw;
                }
            }
        }

        /// <summary>
        /// The replacement must open, unseal and hold every record it was given before the
        /// live file is touched. A file that cannot be read back is not a store, it is a
        /// file that looks like one.
        /// </summary>
        private void VerifyReplacement(string path, List<OfflineStaffCredential> expected)
        {
            var raw = File.ReadAllText(path, Encoding.UTF8);
            if (!raw.StartsWith(Prefix, StringComparison.Ordinal))
                throw new InvalidDataException("staff verifier replacement is not sealed");
            var plain = _protector.Unprotect(Convert.FromBase64String(raw.Substring(Prefix.Length)));
            var back = JsonSerializer.Deserialize<List<OfflineStaffCredential>>(
                Encoding.UTF8.GetString(plain), OfflineStaffJson.Options);
            if (back == null || back.Count != expected.Count)
                throw new InvalidDataException("staff verifier replacement did not read back");
            foreach (var want in expected)
            {
                var got = back.Find(c => c != null && string.Equals(c.StaffId, want.StaffId, StringComparison.Ordinal));
                if (got == null || !string.Equals(got.Hash, want.Hash, StringComparison.Ordinal))
                    throw new InvalidDataException("staff verifier replacement lost a record");
            }
        }

        private static void TryDelete(string path)
        {
            try { if (File.Exists(path)) File.Delete(path); } catch { /* the old file is what matters */ }
        }

        /// <summary>Set or replace one person's password. Called on first successful online
        /// sign-in, and by the owner's offline reset.</summary>
        public void SetPassword(string staffId, string username, string password, DateTimeOffset nowUtc)
        {
            if (string.IsNullOrWhiteSpace(staffId)) throw new ArgumentException("staffId required");
            if (string.IsNullOrEmpty(password)) throw new ArgumentException("password required");
            lock (Gate)
            {
                var list = Load();
                list.RemoveAll(c => string.Equals(c.StaffId, staffId, StringComparison.Ordinal));
                list.Add(Make(staffId, username, password, nowUtc));
                Save(list);
            }
        }

        public bool Remove(string staffId)
        {
            lock (Gate)
            {
                var list = Load();
                var removed = list.RemoveAll(c => string.Equals(c.StaffId, staffId, StringComparison.Ordinal)) > 0;
                if (removed) Save(list);
                return removed;
            }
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

        /// <summary>
        /// PBKDF2-HMAC-SHA256, written out because this project targets netstandard2.0 and
        /// that target has no Rfc2898DeriveBytes constructor that takes a hash algorithm
        /// (CS1729: the four-argument form arrived after it). Doing it by hand keeps SHA-256
        /// rather than falling back to the SHA-1 the old constructors give, which is the
        /// whole point of the slow hash.
        ///
        /// This is RFC 8018 section 5.2 with hLen = 32. Proved against the published
        /// PBKDF2-HMAC-SHA256 vectors in OfflineStaffAuthTests, not against itself.
        /// </summary>
        internal static byte[] Derive(string password, byte[] salt, int iterations, int length = HashBytes)
        {
            if (password == null) throw new ArgumentNullException("password");
            if (salt == null) throw new ArgumentNullException("salt");
            if (iterations < 1) throw new ArgumentOutOfRangeException("iterations");
            if (length < 1) throw new ArgumentOutOfRangeException("length");

            using (var hmac = new HMACSHA256(Encoding.UTF8.GetBytes(password)))
            {
                var hLen = hmac.HashSize / 8;
                var blocks = (length + hLen - 1) / hLen;
                var output = new byte[length];
                var first = new byte[salt.Length + 4];
                Buffer.BlockCopy(salt, 0, first, 0, salt.Length);
                var offset = 0;
                for (var block = 1; block <= blocks; block++)
                {
                    first[salt.Length] = (byte)(block >> 24);
                    first[salt.Length + 1] = (byte)(block >> 16);
                    first[salt.Length + 2] = (byte)(block >> 8);
                    first[salt.Length + 3] = (byte)block;

                    var u = hmac.ComputeHash(first);
                    var t = (byte[])u.Clone();
                    for (var round = 1; round < iterations; round++)
                    {
                        u = hmac.ComputeHash(u);
                        for (var i = 0; i < hLen; i++) t[i] ^= u[i];
                    }
                    var take = Math.Min(hLen, length - offset);
                    Buffer.BlockCopy(t, 0, output, offset, take);
                    offset += take;
                }
                return output;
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

        /// <summary>Rows that could not be read at all, from the last Unsynced() call. A torn
        /// row is lost, but it must not be lost silently: the sync reports this count.</summary>
        public int UnreadableLines { get; private set; }

        public void Append(Entry entry)
        {
            if (_path == null || entry == null) return;
            var dir = Path.GetDirectoryName(_path);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            // An append interrupted mid-row leaves a fragment with no newline. Appending to
            // it would join a whole record onto that fragment, and Unsynced would then throw
            // away the good record too. Terminating the fragment first keeps it on its own
            // line, so the damage stays one row wide.
            if (File.Exists(_path) && !EndsWithNewline(_path))
                File.AppendAllText(_path, "\n", Encoding.UTF8);
            File.AppendAllText(_path, JsonSerializer.Serialize(entry, OfflineStaffJson.Options) + "\n", Encoding.UTF8);
        }

        private static bool EndsWithNewline(string path)
        {
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                if (fs.Length == 0) return true;
                fs.Seek(-1, SeekOrigin.End);
                return fs.ReadByte() == '\n';
            }
        }

        public List<Entry> Unsynced()
        {
            var list = new List<Entry>();
            UnreadableLines = 0;
            if (_path == null || !File.Exists(_path)) return list;
            foreach (var line in File.ReadAllLines(_path, Encoding.UTF8))
            {
                if (string.IsNullOrWhiteSpace(line)) continue;
                Entry e;
                try { e = JsonSerializer.Deserialize<Entry>(line, OfflineStaffJson.Options); }
                catch (JsonException) { UnreadableLines++; continue; }   // a torn last line must not hide the rest
                if (e != null && !e.Synced) list.Add(e);
            }
            return list;
        }
    }
}
