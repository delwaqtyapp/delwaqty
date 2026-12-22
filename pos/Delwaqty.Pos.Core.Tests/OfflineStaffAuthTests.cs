using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using Delwaqty.Pos.Core.Protection;
using Delwaqty.Pos.Core.Staff;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// Signing in with no network. The verifier is what the device can check; the roster is
    /// what decides who may sign in at all, and the two are deliberately separate.
    /// </summary>
    public sealed class OfflineStaffAuthTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "offlineauth-" + Guid.NewGuid().ToString("N"));
        private static readonly DateTimeOffset Now = new DateTimeOffset(2026, 12, 7, 0, 0, 0, TimeSpan.Zero);

        public void Dispose()
        {
            try { if (Directory.Exists(_dir)) Directory.Delete(_dir, true); } catch { }
        }

        private static StaffRoster Roster(params StaffMember[] members)
        {
            var r = new StaffRoster { Enabled = true, PulledAtUtc = Now };
            r.Members.AddRange(members);
            return r;
        }

        private static StaffMember Member(string id, string username, bool active = true)
        {
            return new StaffMember
            {
                Id = id, Username = username, FullName = username, Role = "cashier",
                BranchId = "b1", IsActive = active,
            };
        }

        private OfflineStaffStore Store()
        {
            Directory.CreateDirectory(_dir);
            return new OfflineStaffStore(Path.Combine(_dir, OfflineStaffStore.FileName), new PlaintextProtector());
        }

        [Fact]
        public void The_right_password_signs_a_person_in_with_no_network()
        {
            var store = Store();
            store.SetPassword("s1", "ahmed", "correct horse battery", Now);
            var signIn = new OfflineStaffSignIn(() => Roster(Member("s1", "ahmed")), store);

            var result = signIn.SignIn("ahmed", "correct horse battery", Now);

            Assert.True(result.Ok);
            Assert.Equal("s1", result.Session.StaffId);
            Assert.True(result.Session.Offline);
        }

        [Fact]
        public void The_username_is_matched_the_way_a_person_types_it()
        {
            var store = Store();
            store.SetPassword("s1", "Ahmed", "pw-123456", Now);
            var signIn = new OfflineStaffSignIn(() => Roster(Member("s1", "Ahmed")), store);

            Assert.True(signIn.SignIn("  ahmed ", "pw-123456", Now).Ok);
        }

        [Fact]
        public void A_wrong_password_is_refused()
        {
            var store = Store();
            store.SetPassword("s1", "ahmed", "right", Now);
            var signIn = new OfflineStaffSignIn(() => Roster(Member("s1", "ahmed")), store);

            var result = signIn.SignIn("ahmed", "wrong", Now);

            Assert.False(result.Ok);
            Assert.Equal(OfflineSignInOutcome.WrongPassword, result.Outcome);
        }

        [Fact]
        public void A_person_the_roster_does_not_know_is_refused_even_with_the_right_password()
        {
            var store = Store();
            store.SetPassword("s1", "ahmed", "pw", Now);
            var signIn = new OfflineStaffSignIn(() => Roster(), store);

            Assert.Equal(OfflineSignInOutcome.NotOnRoster, signIn.SignIn("ahmed", "pw", Now).Outcome);
        }

        [Fact]
        public void A_deactivated_person_keeps_his_verifier_and_still_cannot_sign_in()
        {
            // The case that matters: the verifier is a device fact, the roster is the
            // authorization. Removing someone must not require wiping the verifier, and
            // having one must never be enough on its own.
            var store = Store();
            store.SetPassword("s1", "ahmed", "pw", Now);
            var signIn = new OfflineStaffSignIn(() => Roster(Member("s1", "ahmed", active: false)), store);

            var result = signIn.SignIn("ahmed", "pw", Now);

            Assert.False(result.Ok);
            Assert.Equal(OfflineSignInOutcome.NotOnRoster, result.Outcome);
            Assert.True(store.Has("s1"));
        }

        [Fact]
        public void No_verifier_reads_the_same_as_a_wrong_password_to_the_counter()
        {
            var store = Store();
            var signIn = new OfflineStaffSignIn(() => Roster(Member("s1", "ahmed")), store);

            Assert.Equal(OfflineSignInOutcome.NoVerifier, signIn.SignIn("ahmed", "anything", Now).Outcome);
        }

        [Fact]
        public void The_file_holds_no_password_and_is_sealed()
        {
            var store = Store();
            store.SetPassword("s1", "ahmed", "SuperSecret123", Now);
            var raw = File.ReadAllText(Path.Combine(_dir, OfflineStaffStore.FileName), Encoding.UTF8);

            Assert.StartsWith("DP2:", raw);
            Assert.DoesNotContain("SuperSecret123", raw, StringComparison.Ordinal);
            Assert.DoesNotContain("ahmed", raw, StringComparison.Ordinal);
        }

        [Fact]
        public void Two_people_with_the_same_password_get_different_verifiers()
        {
            // Per-person salt: a shop where everyone typed 123456 must not look like one
            // verifier copied twice.
            var store = Store();
            store.SetPassword("s1", "a", "123456", Now);
            store.SetPassword("s2", "b", "123456", Now);
            var all = store.Load();

            Assert.Equal(2, all.Count);
            Assert.NotEqual(all[0].Hash, all[1].Hash);
        }

        [Fact]
        public void Replacing_a_password_invalidates_the_old_one()
        {
            var store = Store();
            store.SetPassword("s1", "ahmed", "old", Now);
            store.SetPassword("s1", "ahmed", "new", Now.AddMinutes(1));
            var signIn = new OfflineStaffSignIn(() => Roster(Member("s1", "ahmed")), store);

            Assert.False(signIn.SignIn("ahmed", "old", Now).Ok);
            Assert.True(signIn.SignIn("ahmed", "new", Now).Ok);
            Assert.Single(store.Load());
        }

        [Fact]
        public void An_offline_reset_leaves_a_trail_that_waits_for_the_next_sync()
        {
            Directory.CreateDirectory(_dir);
            var audit = new OfflineStaffAudit(Path.Combine(_dir, OfflineStaffAudit.FileName));
            audit.Append(new OfflineStaffAudit.Entry
            {
                At = Now.UtcDateTime.ToString("o"),
                ActorStaffId = "owner-1", ActorUsername = "owner",
                SubjectStaffId = "s1", SubjectUsername = "ahmed",
                Kind = "reset", Synced = false,
            });

            var pending = audit.Unsynced();
            Assert.Single(pending);
            Assert.Equal("owner-1", pending[0].ActorStaffId);
            Assert.Equal("s1", pending[0].SubjectStaffId);
        }

        [Theory]
        [InlineData(1, "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")]
        [InlineData(2, "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43")]
        [InlineData(4096, "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")]
        public void The_derivation_matches_the_published_pbkdf2_sha256_vectors(int iterations, string expectedHex)
        {
            // P = "password", S = "salt", dkLen = 32, the PBKDF2-HMAC-SHA256 vectors everyone
            // publishes. A hand-written KDF proved only by round-tripping through itself is
            // how a wrong KDF ships: it would agree with itself forever.
            var got = OfflineStaffStore.Derive("password", Encoding.UTF8.GetBytes("salt"), iterations, 32);
            var hex = BitConverter.ToString(got).Replace("-", "").ToLowerInvariant();
            Assert.Equal(expectedHex, hex);
        }

        [Fact]
        public void Every_saved_credential_reads_back_with_its_fields()
        {
            // The default serializer options ignore public fields, so every record used to be
            // written as {} and read back with a null StaffId: offline sign-in answered
            // NoVerifier for everybody, silently. This asserts the record survived the file.
            var store = Store();
            store.SetPassword("s1", "ahmed", "pw-123456", Now);

            var all = store.Load();

            Assert.Single(all);
            Assert.Equal("s1", all[0].StaffId);
            Assert.Equal("ahmed", all[0].Username);
            Assert.False(string.IsNullOrEmpty(all[0].Salt));
            Assert.False(string.IsNullOrEmpty(all[0].Hash));
            Assert.True(all[0].Iterations >= 210000);
        }

        [Fact]
        public void A_second_save_keeps_the_previous_store_as_a_backup()
        {
            // The live file is replaced, not deleted and rewritten: the previous version is
            // kept beside it, so a replacement that turns out to be wrong is recoverable.
            var path = Path.Combine(_dir, OfflineStaffStore.FileName);
            var store = Store();
            store.SetPassword("s1", "ahmed", "pw-123456", Now);
            store.SetPassword("s2", "mona", "pw-654321", Now);

            Assert.True(File.Exists(path + ".bak"));
            Assert.Equal(2, store.Load().Count);
            Assert.True(new OfflineStaffSignIn(() => Roster(Member("s1", "ahmed")), store)
                .SignIn("ahmed", "pw-123456", Now).Ok);
        }

        [Fact]
        public void A_reset_appended_after_a_torn_tail_is_not_lost()
        {
            Directory.CreateDirectory(_dir);
            var path = Path.Combine(_dir, OfflineStaffAudit.FileName);
            // An append interrupted mid-row: a fragment with no newline at the end.
            File.WriteAllText(path, "{\"At\":\"2026-12-07T00:00:00Z\",\"Kind\":\"reset\"}\n{\"At\":\"tor",
                Encoding.UTF8);
            var audit = new OfflineStaffAudit(path);

            audit.Append(new OfflineStaffAudit.Entry
            {
                At = "2026-12-07T00:05:00Z", ActorStaffId = "owner-1", ActorUsername = "owner",
                SubjectStaffId = "s1", SubjectUsername = "ahmed", Kind = "reset", Synced = false,
            });

            // Two rows are readable and must be: the first is a complete record that
            // happened to be followed by a fragment, and the fragment is the only damage.
            // The point of the test is that the reset appended afterwards is one of them -
            // before the fix it was joined onto the fragment and thrown away with it.
            var pending = audit.Unsynced();
            Assert.Equal(2, pending.Count);
            Assert.Equal("s1", pending[1].SubjectStaffId);
            Assert.Equal("owner-1", pending[1].ActorStaffId);
            Assert.Equal(1, audit.UnreadableLines);   // the torn fragment, counted not hidden
        }

        [Fact]
        public void A_torn_line_in_the_audit_does_not_hide_the_rows_around_it()
        {
            Directory.CreateDirectory(_dir);
            var path = Path.Combine(_dir, OfflineStaffAudit.FileName);
            File.WriteAllText(path,
                "{\"At\":\"2026-12-07T00:00:00Z\",\"ActorStaffId\":\"o\",\"SubjectStaffId\":\"s1\",\"Kind\":\"reset\",\"Synced\":false}\n" +
                "{\"At\":\"torn\n" +
                "{\"At\":\"2026-12-07T00:01:00Z\",\"ActorStaffId\":\"o\",\"SubjectStaffId\":\"s2\",\"Kind\":\"reset\",\"Synced\":false}\n",
                Encoding.UTF8);

            var pending = new OfflineStaffAudit(path).Unsynced();

            Assert.Equal(2, pending.Count);
        }
    }
}
