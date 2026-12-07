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
        // Built, not written out: see the note in VerifierMacTests.
        private static readonly string Secret = new string('a', 32);
        private const string Merchant = "9f1c2f5e-1111-4000-8000-000000000000";
        private const string Device = "9f1c2f5e-2222-4000-8000-000000000000";

        private readonly string _dir = Path.Combine(Path.GetTempPath(), "roster-" + Guid.NewGuid().ToString("N"));
        private readonly TestProtector _protector = TestProtector.New();

        public SealedRosterStoreTests() { Directory.CreateDirectory(_dir); }
        public void Dispose() { try { Directory.Delete(_dir, true); } catch { } }

        private string Path_ => SealedRosterStore.PathFor(_dir);

        private SealedRosterStore Store(string secret = null)
            => new SealedRosterStore(Path_, _protector, () => secret ?? Secret);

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
            Store(new string('b', 32)).Save(Merchant, Device, 1, Roster());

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
            new OfflineStaffStore(legacyPath, _protector).Save(Roster());

            var result = Store().LoadOrMigrateFromLegacy(legacyPath, Merchant, Device, 1);

            Assert.Equal(RosterFilesState.Migrated, result.FilesState);
            Assert.Equal(RosterLoadStatus.Loaded, result.Status);
            Assert.Equal(2, result.Roster.Count);
            Assert.Equal("owner", result.Roster[0].Username);
            Assert.True(File.Exists(legacyPath));
            Assert.Equal(RosterFilesState.BothFilesPresent, Store().LoadOrMigrateFromLegacy(legacyPath, Merchant, Device, 1).FilesState);
        }

        [Fact]
        public void Migrating_twice_changes_nothing_the_second_time()
        {
            var legacyPath = OfflineStaffStore.PathFor(_dir);
            new OfflineStaffStore(legacyPath, _protector).Save(Roster());

            Store().LoadOrMigrateFromLegacy(legacyPath, Merchant, Device, 1);
            var first = File.ReadAllBytes(Path_);

            var second = Store().LoadOrMigrateFromLegacy(legacyPath, Merchant, Device, 1);

            Assert.Equal(RosterFilesState.BothFilesPresent, second.FilesState);
            Assert.Equal(first, File.ReadAllBytes(Path_));
        }

        [Fact]
        public void A_sealed_roster_alone_is_the_clean_state()
        {
            Store().Save(Merchant, Device, 1, Roster());

            var result = Store().LoadOrMigrateFromLegacy(OfflineStaffStore.PathFor(_dir), Merchant, Device, 1);

            Assert.Equal(RosterFilesState.SealedOnly, result.FilesState);
            Assert.Equal(RosterLoadStatus.Loaded, result.Status);
            Assert.Null(SealedRosterStore.DescribeForOperator(RosterFilesState.SealedOnly));
        }

        [Fact]
        public void A_broken_sealed_roster_is_not_papered_over_with_the_old_plain_file()
        {
            // The one thing the migration must never do: fall back to the un-MAC'd file when
            // the sealed one fails, because then breaking the sealed file is a way around it.
            var legacyPath = OfflineStaffStore.PathFor(_dir);
            new OfflineStaffStore(legacyPath, _protector).Save(Roster());
            Store().Save(Merchant, Device, 1, Roster());
            File.WriteAllText(Path_, "DELWQ-ROSTER-SEALED-v1\nnot\nverifiable\n", Encoding.UTF8);

            var result = Store().LoadOrMigrateFromLegacy(legacyPath, Merchant, Device, 1);

            Assert.Equal(RosterFilesState.SealedRejected, result.FilesState);
            Assert.Equal(RosterLoadStatus.Rejected, result.Status);
            Assert.Empty(result.Roster);
            Assert.NotNull(SealedRosterStore.DescribeForOperator(RosterFilesState.SealedRejected));
        }

        [Fact]
        public void An_old_file_that_will_not_open_is_named_as_such()
        {
            var legacyPath = OfflineStaffStore.PathFor(_dir);
            File.WriteAllText(legacyPath, "not a sealed staff file", Encoding.UTF8);

            var result = Store().LoadOrMigrateFromLegacy(legacyPath, Merchant, Device, 1);

            Assert.Equal(RosterFilesState.LegacyUnreadable, result.FilesState);
            Assert.Equal(RosterLoadStatus.Rejected, result.Status);
            Assert.False(File.Exists(Path_));
        }

        [Fact]
        public void Every_state_that_needs_an_operator_says_something()
        {
            Assert.Null(SealedRosterStore.DescribeForOperator(RosterFilesState.NoFiles));
            Assert.Null(SealedRosterStore.DescribeForOperator(RosterFilesState.SealedOnly));
            foreach (RosterFilesState st in new[]
            {
                RosterFilesState.BothFilesPresent, RosterFilesState.Migrated,
                RosterFilesState.LegacyOnly, RosterFilesState.SealedRejected,
                RosterFilesState.LegacyUnreadable
            })
            {
                Assert.False(string.IsNullOrWhiteSpace(SealedRosterStore.DescribeForOperator(st)), st.ToString());
            }
        }
    }
}
