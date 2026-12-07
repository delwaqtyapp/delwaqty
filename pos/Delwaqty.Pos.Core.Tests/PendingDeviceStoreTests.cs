using System;
using System.IO;
using System.Text;
using Delwaqty.Pos.Core.Protection;
using Delwaqty.Pos.Core.Staff;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The pending credential is the proof that a device is the one that collected a shop's
    /// queue, and the server shows it exactly once. These are the promises the claim relies
    /// on: it is not in the clear on disk, another account cannot adopt it, and a file that
    /// will not open is reported as unreadable rather than as absent.
    /// </summary>
    public sealed class PendingDeviceStoreTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "pendingdev-" + Guid.NewGuid().ToString("N"));
        private readonly string _path;
        private readonly ILocalProtector _protector = new ReversibleProtector();

        public PendingDeviceStoreTests()
        {
            Directory.CreateDirectory(_dir);
            _path = PendingDeviceStore.PathFor(_dir);
        }

        public void Dispose()
        {
            try { Directory.Delete(_dir, true); } catch (Exception) { }
        }

        private PendingDevice Device(string secret = "s3cr3t-value-0123456789abcdef")
        {
            return new PendingDevice
            {
                PendingId = "9f1c2f5e-1111-4000-8000-000000000000",
                Secret = secret,
                LocalShopId = "local-user-1",
                UserId = "user-1",
                ExpiresAtUtc = new DateTimeOffset(2026, 12, 14, 10, 0, 0, TimeSpan.Zero),
            };
        }

        [Fact]
        public void A_saved_credential_reads_back_for_the_account_that_enrolled_it()
        {
            var saved = Device();
            PendingDeviceStore.Save(_path, saved, _protector);

            bool unreadable;
            var loaded = PendingDeviceStore.TryLoad(_path, "user-1", _protector, out unreadable);

            Assert.False(unreadable);
            Assert.NotNull(loaded);
            Assert.Equal(saved.PendingId, loaded.PendingId);
            Assert.Equal(saved.Secret, loaded.Secret);
            Assert.Equal("local-user-1", loaded.LocalShopId);
            Assert.Equal(saved.ExpiresAtUtc, loaded.ExpiresAtUtc);
        }

        [Fact]
        public void The_secret_is_not_in_the_file_in_the_clear()
        {
            var device = Device("plain-secret-that-must-not-appear");
            PendingDeviceStore.Save(_path, device, _protector);

            var bytes = File.ReadAllText(_path);
            Assert.DoesNotContain("plain-secret-that-must-not-appear", bytes);
        }

        [Fact]
        public void Another_accounts_credential_is_absent_not_broken()
        {
            PendingDeviceStore.Save(_path, Device(), _protector);

            bool unreadable;
            var loaded = PendingDeviceStore.TryLoad(_path, "user-2", _protector, out unreadable);

            Assert.Null(loaded);
            Assert.False(unreadable);
        }

        [Fact]
        public void A_file_that_will_not_open_is_unreadable_not_absent()
        {
            File.WriteAllText(_path, "not a sealed credential");

            bool unreadable;
            var loaded = PendingDeviceStore.TryLoad(_path, "user-1", _protector, out unreadable);

            Assert.Null(loaded);
            Assert.True(unreadable);
        }

        [Fact]
        public void A_file_with_the_seal_prefix_but_a_broken_body_is_unreadable_too()
        {
            // The other half of the same promise: a body that cannot be unsealed reaches the
            // failure path rather than the prefix check, and must still be reported as
            // unreadable - a file that opens and then fails is the case a caller most needs
            // to be told about.
            File.WriteAllText(_path, "DP3:this-is-not-base64!!");

            bool unreadable;
            var loaded = PendingDeviceStore.TryLoad(_path, "user-1", _protector, out unreadable);

            Assert.Null(loaded);
            Assert.True(unreadable);
        }

        [Fact]
        public void No_file_at_all_is_absent()
        {
            bool unreadable;
            Assert.Null(PendingDeviceStore.TryLoad(_path, "user-1", _protector, out unreadable));
            Assert.False(unreadable);
        }

        [Fact]
        public void Saving_over_a_credential_replaces_it_and_leaves_no_temporary_file()
        {
            PendingDeviceStore.Save(_path, Device("first-secret"), _protector);
            var second = Device("second-secret");
            second.PendingId = "9f1c2f5e-2222-4000-8000-000000000000";
            PendingDeviceStore.Save(_path, second, _protector);

            Assert.Empty(Directory.GetFiles(_dir, "*.tmp"));
            bool unreadable;
            var loaded = PendingDeviceStore.TryLoad(_path, "user-1", _protector, out unreadable);
            Assert.False(unreadable);
            Assert.Equal("9f1c2f5e-2222-4000-8000-000000000000", loaded.PendingId);
            Assert.Equal("second-secret", loaded.Secret);
        }

        [Fact]
        public void A_credential_that_is_past_its_expiry_still_loads_so_the_claim_can_refuse_it()
        {
            var device = Device();
            device.ExpiresAtUtc = DateTimeOffset.UtcNow.AddDays(-1);
            PendingDeviceStore.Save(_path, device, _protector);

            bool unreadable;
            var loaded = PendingDeviceStore.TryLoad(_path, "user-1", _protector, out unreadable);

            Assert.False(unreadable);
            Assert.NotNull(loaded);
            Assert.True(loaded.ExpiresAtUtc < DateTimeOffset.UtcNow);
        }

        /// <summary>A stand-in for DPAPI that is reversible in-process, so the tests can run anywhere.</summary>
        private sealed class ReversibleProtector : ILocalProtector
        {
            public string Name { get { return "test-reversible"; } }

            public byte[] Protect(byte[] plain)
            {
                var copy = (byte[])plain.Clone();
                for (var i = 0; i < copy.Length; i++) copy[i] ^= 0x5A;
                return copy;
            }

            public byte[] Unprotect(byte[] blob)
            {
                return Protect(blob);
            }
        }
    }
}
