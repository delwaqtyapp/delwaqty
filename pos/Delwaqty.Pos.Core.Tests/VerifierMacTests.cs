using System;
using System.Text;
using Delwaqty.Pos.Core.Staff;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The verifier MAC binds a roster to one merchant, one device and one epoch. These tests
    /// are about the three ways that can be broken: a key that is the device secret itself, a
    /// payload whose form can change under a rewrite, and an identity that is not inside the
    /// MAC at all.
    /// </summary>
    public sealed class VerifierMacTests
    {
        // Built rather than written out, so no scanner has to decide whether this is a
        // credential. A quoted high-entropy literal next to the word "secret" is exactly what
        // generic-api-key looks for, and a scanner that cries wolf on a fixture is one people
        // learn to click past. Zero entropy, no literal, nothing to suppress.
        private static readonly string Secret = new string('a', 32);
        private const string Merchant = "9f1c2f5e-1111-4000-8000-000000000000";
        private const string Device = "9f1c2f5e-2222-4000-8000-000000000000";
        private const string Fields = "owner|pbkdf2|310000|salt-a|hash-a";
        private static readonly byte[] Stored = Encoding.UTF8.GetBytes(Fields);

        private static byte[] Hex(string s)
        {
            var b = new byte[s.Length / 2];
            for (var i = 0; i < b.Length; i++) b[i] = Convert.ToByte(s.Substring(i * 2, 2), 16);
            return b;
        }

        private static string ToHex(byte[] b)
        {
            var sb = new StringBuilder(b.Length * 2);
            foreach (var x in b) sb.Append(x.ToString("x2"));
            return sb.ToString();
        }

        [Fact]
        public void The_derivation_is_HKDF_SHA256_by_the_RFC_5869_vector()
        {
            // RFC 5869, Test Case 1 (SHA-256).
            var ikm = new byte[22];
            for (var i = 0; i < ikm.Length; i++) ikm[i] = 0x0b;
            var salt = Hex("000102030405060708090a0b0c");
            var info = Hex("f0f1f2f3f4f5f6f7f8f9");

            var okm = VerifierMac.HkdfSha256(ikm, salt, info, 42);

            Assert.Equal("3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865",
                ToHex(okm));
        }

        [Fact]
        public void The_key_is_derived_and_is_not_the_device_secret()
        {
            var key = VerifierMac.DeriveKey(Secret);

            Assert.Equal(32, key.Length);
            Assert.NotEqual(Secret, Encoding.UTF8.GetString(key));
            Assert.NotEqual(ToHex(Encoding.UTF8.GetBytes(Secret)), ToHex(key));
            Assert.Equal(ToHex(key), ToHex(VerifierMac.DeriveKey(Secret)));
            Assert.NotEqual(ToHex(key), ToHex(VerifierMac.DeriveKey(Secret + "x")));
        }

        [Fact]
        public void The_payload_starts_with_the_domain_separation_prefix_and_carries_the_identity()
        {
            var payload = Encoding.UTF8.GetString(VerifierMac.PayloadBytes(Merchant, Device, 7, Stored));

            Assert.StartsWith(VerifierMac.PayloadPrefix, payload);
            var parts = payload.Substring(VerifierMac.PayloadPrefix.Length).Split('\n');
            Assert.Equal(Merchant, parts[0]);
            Assert.Equal(Device, parts[1]);
            Assert.Equal("7", parts[2]);
            Assert.Equal(Fields, parts[3]);
            // The stored bytes are appended verbatim, byte for byte - never re-serialized.
            Assert.EndsWith(Fields, payload);
        }

        [Fact]
        public void A_mac_verifies_for_the_identity_it_was_made_for()
        {
            var mac = VerifierMac.Compute(Secret, Merchant, Device, 3, Stored);

            Assert.True(VerifierMac.Verify(Secret, Merchant, Device, 3, Stored, mac));
            Assert.True(VerifierMac.Verify(Secret, Merchant, Device, 3, Stored, mac.ToUpperInvariant()));
        }

        [Fact]
        public void A_mac_from_one_merchant_does_not_verify_on_another()
        {
            var mac = VerifierMac.Compute(Secret, Merchant, Device, 3, Stored);

            Assert.False(VerifierMac.Verify(Secret, "9f1c2f5e-3333-4000-8000-000000000000", Device, 3, Stored, mac));
        }

        [Fact]
        public void A_mac_from_one_device_does_not_verify_on_another()
        {
            var mac = VerifierMac.Compute(Secret, Merchant, Device, 3, Stored);

            Assert.False(VerifierMac.Verify(Secret, Merchant, "9f1c2f5e-4444-4000-8000-000000000000", 3, Stored, mac));
        }

        [Fact]
        public void A_mac_from_an_earlier_roster_epoch_does_not_verify_as_current()
        {
            var mac = VerifierMac.Compute(Secret, Merchant, Device, 2, Stored);

            Assert.False(VerifierMac.Verify(Secret, Merchant, Device, 3, Stored, mac));
        }

        [Fact]
        public void A_changed_verifier_field_invalidates_the_mac()
        {
            var mac = VerifierMac.Compute(Secret, Merchant, Device, 3, Stored);

            Assert.False(VerifierMac.Verify(Secret, Merchant, Device, 3, Encoding.UTF8.GetBytes("owner|pbkdf2|310000|salt-a|hash-b"), mac));
        }

        [Fact]
        public void Verification_fails_closed_on_everything_it_cannot_check()
        {
            var mac = VerifierMac.Compute(Secret, Merchant, Device, 3, Stored);

            Assert.False(VerifierMac.Verify(Secret, Merchant, Device, 3, Stored, null));
            Assert.False(VerifierMac.Verify(Secret, Merchant, Device, 3, Stored, ""));
            Assert.False(VerifierMac.Verify(Secret, Merchant, Device, 3, Stored, "not-hex"));
            Assert.False(VerifierMac.Verify(Secret, Merchant, Device, 3, Stored, mac.Substring(0, mac.Length - 2)));
            Assert.False(VerifierMac.Verify(null, Merchant, Device, 3, Stored, mac));
        }
    }
}
