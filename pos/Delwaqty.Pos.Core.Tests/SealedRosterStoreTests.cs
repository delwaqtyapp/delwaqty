using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using Delwaqty.Pos.Core.Staff;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The sealed roster is the file a till trusts when it has no network. These tests are
    /// about the three ways it can lie: a tampered file that loads, a file from another till
    /// that loads, and a file that verifies but cannot be used being reported as an empty
    /// roster.
    /// </summary>
    public sealed class SealedRosterStoreTests : IDisposable
    {
        private const string Secret = "device-secret-aaaaaaaaaaaaaaaaaaaa";
        private const string Merchant = "9f1c2f5e-1111-4000-8000-000000000000";
        private const string Device = "9f1c2f5e-2222-4000-8000-000000000000";

        private readonly string _dir = Path.Combine(Path.GetTempPath(), "roster-" + Guid.NewGuid().ToString("N"));
        private readonly TestProtector _protector = TestProtector.New();

        public SealedRosterStoreTests() { Directory.CreateDirectory(_dir); }
        public void Dispose() { try { Directory.Delete(_dir, true); } catch { } }

        private string Path_ => SealedRosterStore.PathFor(_dir);

        private SealedRosterStore Store(string secret = Secret)
            => new SealedRosterStore(Path_, _protector, () => secret);

        private static List<OfflineStaffCredential> Roster() => new List<OfflineStaffCredential>
        {
            new OfflineStaffCredential { StaffId = "s1", Username = "owner", Salt = "c2FsdA==", Hash = "aGFzaA==", Iterations = 310000, UpdatedAt = "2026-12-07T10:00:00Z" },
            new OfflineStaffCredential { StaffId = "s2", Username = "cashier", Salt = "c2FsdA==", Hash = "aGFzaDI=", Iterations = 310000, UpdatedAt = "2026-12-07T10:00:00Z" }
        };

        [Fact]
        public void A_saved_roster_loads_back()
        {
            Store().Save(Merchant, Device, 1, Roster());

            var result = Store().Load();

            Assert.Equal(RosterLoadStatus.Loaded, result.Status);
            Assert.Equal(2, result.Roster.Count);
            Assert.Equal("owner", result.Roster[0].Username);
            Assert.Equal("aGFzaDI=", result.Roster[1].Hash);
        }

        [Fact]
        public void An_absent_file_is_absent_and_not_a_rejection()
        {
            var result = Store().Load();

            Assert.Equal(RosterLoadStatus.Absent, result.Status);
            Assert.Empty(result.Roster);
        }

        [Fact]
        public void A_tampered_roster_is_refused()
        {
            Store().Save(Merchant, Device, 1, Roster());
            var lines = File.ReadAllText(Path_).Replace("\r\n", "\n").Split('\n');
            var blob = lines[5];
            var flipped = (blob[0] == 'A' ? 'B' : 'A') + blob.Substring(1);
            lines[5] = flipped;
            File.WriteAllText(Path_, string.Join("\n", lines), Encoding.UTF8);

            var result = Store().Load();

            Assert.Equal(RosterLoadStatus.Rejected, result.Status);
            Assert.Contains("MAC does not verify", result.Reason);
            Assert.Empty(result.Roster);
        }

        [Fact]
        public void A_roster_signed_by_another_device_is_refused()
        {
            Store("another-devices-secret-bbbbbbbbbbbbbb").Save(Merchant, Device, 1, Roster());

            var result = Store().Load();

            Assert.Equal(RosterLoadStatus.Rejected, result.Status);
            Assert.Contains("MAC does not verify", result.Reason);
        }

        [Fact]
        public void A_roster_replayed_as_a_later_epoch_is_refused()
        {
            Store().Save(Merchant, Device, 1, Roster());
            var lines = File.ReadAllText(Path_).Replace("\r\n", "\n").Split('\n');
            lines[3] = "2";
            File.WriteAllText(Path_, string.Join("\n", lines), Encoding.UTF8);

            var result = Store().Load();

            Assert.Equal(RosterLoadStatus.Rejected, result.Status);
        }

        [Fact]
        public void A_file_that_verifies_but_will_not_deserialize_is_refused_not_treated_as_empty()
        {
            // Built by hand so the MAC is genuinely correct: this is the case that separates
            // "verified" from "usable". An empty roster here would be a till with no staff and
            // no error to explain it.
            var blob = Convert.ToBase64String(_protector.Protect(Encoding.UTF8.GetBytes("{not a roster")));
            var mac = VerifierMac.Compute(Secret, Merchant, Device, 1, Encoding.ASCII.GetBytes(blob));
            File.WriteAllText(Path_, SealedRosterStore.Header + "\n" + Merchant + "\n" + Device + "\n1\n" + mac + "\n" + blob + "\n", Encoding.UTF8);

            var result = Store().Load();

            Assert.Equal(RosterLoadStatus.Rejected, result.Status);
            Assert.Contains("deserialize", result.Reason);
            Assert.Empty(result.Roster);
        }

        [Fact]
        public void Saving_without_a_device_credential_refuses_rather_than_writing_an_unverified_file()
        {
            Assert.Throws<InvalidOperationException>(() => Store("").Save(Merchant, Device, 1, Roster()));
            Assert.False(File.Exists(Path_));
        }

        [Fact]
        public void An_existing_install_migrates_and_keeps_its_old_file()
        {
            var legacyPath = OfflineStaffStore.PathFor(_dir);
            var legacy = new OfflineStaffStore(legacyPath, _protector);
            legacy.Save(Roster());

            var result = Store().LoadOrMigrateFromLegacy(legacyPath, Merchant, Device, 1, out var migrated);

            Assert.True(migrated);
            Assert.Equal(RosterLoadStatus.Loaded, result.Status);
            Assert.Equal(2, result.Roster.Count);
            Assert.Equal("owner", result.Roster[0].Username);
            Assert.True(File.Exists(legacyPath));
            Assert.Equal(RosterLoadStatus.Loaded, Store().Load().Status);
        }
    }
}
