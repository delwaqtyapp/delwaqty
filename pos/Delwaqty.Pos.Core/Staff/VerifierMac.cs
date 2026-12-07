using System;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace Delwaqty.Pos.Core.Staff
{
    /// <summary>
    /// The MAC that binds the offline verifier set to one merchant, one device and one roster
    /// epoch.
    ///
    /// What it buys, exactly: a process that wants to substitute a verifier set must also find
    /// and unprotect a second secret (the device credential). What it does NOT buy: integrity
    /// against a process running as this Windows user, because the credential sits in the same
    /// DPAPI scope as the roster. That is written here, next to the code, because the next
    /// reader will assume a MAC means integrity and it does not.
    ///
    /// Three rules, each of which is a bug if broken:
    ///
    ///   1. The key is DERIVED from the device secret, never the secret itself. The secret
    ///      proves possession to the server at claim time; a MAC made with it would carry it
    ///      off the PC in a form that cannot be rotated without re-claiming the till.
    ///   2. The payload is a canonical delimited string, never serialized JSON. JSON key order,
    ///      whitespace and number formatting are not stable across a rewrite, so a MAC over
    ///      JSON is a MAC that fails on a till that was upgraded.
    ///   3. merchant_id, device_id and roster_epoch are INSIDE the MAC. Without the identity a
    ///      valid MAC from one merchant's till verifies on another's, which is the one thing a
    ///      roster MAC exists to prevent; without the epoch a verifier from before a rotation
    ///      can be replayed as current.
    ///
    /// There is deliberately no timestamp in the MAC: offline verification cannot check
    /// freshness, so a timestamp here would look like replay protection and provide none.
    /// Freshness, where it matters, belongs in the roster's own content.
    /// </summary>
    public static class VerifierMac
    {
        /// <summary>Domain separation, first in the payload. Versioned: a change is a new label.</summary>
        public const string PayloadPrefix = "delwaqty.verifier.v1\n";

        /// <summary>The HKDF info label. Versioned for the same reason.</summary>
        public const string KeyInfo = "delwaqty/verifier-mac/v1";

        private const int KeyLength = 32;

        /// <summary>
        /// HKDF-SHA256 (RFC 5869), written out because netstandard2.0 has no HKDF. Salt is
        /// empty, as the device secret is already a full-entropy value issued by the server.
        /// </summary>
        public static byte[] DeriveKey(string deviceSecret, string info = KeyInfo)
        {
            if (string.IsNullOrEmpty(deviceSecret)) throw new ArgumentException("device secret required");
            return HkdfSha256(Encoding.UTF8.GetBytes(deviceSecret), new byte[32],
                Encoding.UTF8.GetBytes(info ?? ""), KeyLength);
        }

        /// <summary>
        /// The raw HKDF-SHA256, exposed so the tests can run the RFC 5869 known-answer vector
        /// against it. A derivation proven only against itself proves that it is consistent,
        /// not that it is HKDF - and this is the function the verifier MAC's whole strength
        /// rests on.
        /// </summary>
        public static byte[] HkdfSha256(byte[] ikm, byte[] salt, byte[] info, int length)
        {
            if (ikm == null) throw new ArgumentNullException(nameof(ikm));
            if (salt == null) salt = new byte[32]; // RFC 5869: absent salt is HashLen zeros
            byte[] prk;
            using (var h = new HMACSHA256(salt))
                prk = h.ComputeHash(ikm);
            return Expand(prk, info ?? new byte[0], length);
        }

        private static byte[] Expand(byte[] prk, byte[] info, int length)
        {
            var okm = new byte[length];
            var t = new byte[0];
            var offset = 0;
            byte counter = 1;
            while (offset < length)
            {
                var input = new byte[t.Length + info.Length + 1];
                Buffer.BlockCopy(t, 0, input, 0, t.Length);
                Buffer.BlockCopy(info, 0, input, t.Length, info.Length);
                input[input.Length - 1] = counter;
                using (var h = new HMACSHA256(prk))
                    t = h.ComputeHash(input);
                var take = Math.Min(t.Length, length - offset);
                Buffer.BlockCopy(t, 0, okm, offset, take);
                offset += take;
                counter++;
            }
            return okm;
        }

        /// <summary>
        /// The bytes the MAC covers: the header, then the exact bytes that were written to disk.
        ///
        /// The stored bytes are appended verbatim and never re-serialized first. A MAC over a
        /// serialized object is a MAC whose correctness depends on the writer producing identical
        /// bytes for identical content forever - key order, escaping, number formatting,
        /// whitespace, and whatever the next person changes about the writer's options. That
        /// breaks months later as "tills stopped verifying after an unrelated upgrade", on a
        /// device nobody can debug. Canonicalization is removed from the problem instead.
        /// </summary>
        public static byte[] PayloadBytes(string merchantId, string deviceId, long rosterEpoch, byte[] storedBytes)
        {
            var header = Encoding.UTF8.GetBytes(
                PayloadPrefix +
                (merchantId ?? "") + "\n" +
                (deviceId ?? "") + "\n" +
                rosterEpoch.ToString(CultureInfo.InvariantCulture) + "\n");
            var body = storedBytes ?? new byte[0];
            var all = new byte[header.Length + body.Length];
            Buffer.BlockCopy(header, 0, all, 0, header.Length);
            Buffer.BlockCopy(body, 0, all, header.Length, body.Length);
            return all;
        }

        public static string Compute(string deviceSecret, string merchantId, string deviceId,
            long rosterEpoch, byte[] storedBytes)
        {
            var key = DeriveKey(deviceSecret);
            using (var h = new HMACSHA256(key))
                return ToHex(h.ComputeHash(PayloadBytes(merchantId, deviceId, rosterEpoch, storedBytes)));
        }

        /// <summary>
        /// Constant-time comparison, and fail-closed on every input that cannot be checked: an
        /// empty MAC, a key that will not derive, a payload that cannot be built. Anything that
        /// is not a verified yes is a no.
        /// </summary>
        public static bool Verify(string deviceSecret, string merchantId, string deviceId,
            long rosterEpoch, byte[] storedBytes, string expectedHex)
        {
            if (string.IsNullOrEmpty(expectedHex)) return false;
            string actual;
            try
            {
                actual = Compute(deviceSecret, merchantId, deviceId, rosterEpoch, storedBytes);
            }
            catch (Exception)
            {
                return false;
            }
            return FixedTimeEqualsHex(actual, expectedHex.Trim().ToLowerInvariant());
        }

        private static bool FixedTimeEqualsHex(string a, string b)
        {
            if (a == null || b == null || a.Length != b.Length) return false;
            var diff = 0;
            for (var i = 0; i < a.Length; i++) diff |= a[i] ^ b[i];
            return diff == 0;
        }

        private static string ToHex(byte[] bytes)
        {
            var sb = new StringBuilder(bytes.Length * 2);
            foreach (var b in bytes) sb.Append(b.ToString("x2", CultureInfo.InvariantCulture));
            return sb.ToString();
        }
    }
}
