using System;
using System.IO;
using Delwaqty.Pos.Core.Accounts;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// A shop registered with no network: it exists only on this PC until it is
    /// claimed, and these are the promises the rest of the offline build leans on.
    ///
    ///  - the record is the account's, never the PC's;
    ///  - it runs under the same local scope a standalone buyer already sells into,
    ///    so a shop registered offline keeps the queue it had instead of stranding it;
    ///  - unreadable is reported as unreadable, not as absent, because "absent" makes
    ///    the till register a second shop over the first one's sales;
    ///  - a claim is written once and is not re-pointable from the device.
    /// </summary>
    public sealed class LocalShopStoreTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "localshop-" + Guid.NewGuid().ToString("N"));
        private readonly DateTimeOffset _now = new DateTimeOffset(2026, 12, 7, 10, 0, 0, TimeSpan.Zero);

        public LocalShopStoreTests() { Directory.CreateDirectory(_dir); }

        public void Dispose()
        {
            try { Directory.Delete(_dir, true); } catch (Exception) { }
        }

        [Fact]
        public void A_shop_registered_with_no_network_is_unclaimed_and_reads_back()
        {
            var created = LocalShopStore.Create(_dir, "user-1", "بقالة النور", "grocery", _now);

            Assert.True(LocalShopStore.IsLocalId(created.Id));
            Assert.True(created.Unclaimed);
            var loaded = LocalShopStore.Load(_dir, "user-1");
            Assert.NotNull(loaded);
            Assert.Equal(created.Id, loaded.Id);
            Assert.Equal("بقالة النور", loaded.Name);
            Assert.Equal("grocery", loaded.Type);
            Assert.Equal(_now, loaded.CreatedAtUtc);
            Assert.True(loaded.Unclaimed);
        }

        [Fact]
        public void The_local_shop_runs_in_the_scope_a_standalone_buyer_already_sells_into()
        {
            var shop = LocalShopStore.Create(_dir, "user-1", "ملحمة", "meat", _now);

            Assert.Equal(LocalDataAdoption.LocalMerchantId("user-1"), shop.Id);
            Assert.Equal(MerchantScope.ScopeDir(_dir, LocalDataAdoption.LocalMerchantId("user-1"), "pro"),
                         MerchantScope.ScopeDir(_dir, shop.Id, "pro"));
        }

        [Fact]
        public void The_local_shop_belongs_to_the_account_that_created_it()
        {
            LocalShopStore.Create(_dir, "user-1", "بقالة", "grocery", _now);

            Assert.Null(LocalShopStore.Load(_dir, "user-2"));
            Assert.NotNull(LocalShopStore.Load(_dir, "user-1"));
        }

        [Fact]
        public void A_file_that_cannot_be_read_is_reported_unreadable_not_absent()
        {
            File.WriteAllText(LocalShopStore.PathFor(_dir), "{ this is not json");

            bool unreadable;
            var shop = LocalShopStore.Load(_dir, "user-1", out unreadable);

            Assert.Null(shop);
            Assert.True(unreadable);
        }

        [Fact]
        public void A_record_with_a_platform_id_where_the_local_id_belongs_is_unreadable()
        {
            File.WriteAllText(LocalShopStore.PathFor(_dir),
                "{\"user_id\":\"user-1\",\"shop_id\":\"9f1c2f5e-0000-4000-8000-000000000000\",\"name\":\"x\",\"type\":\"grocery\"}");

            bool unreadable;
            Assert.Null(LocalShopStore.Load(_dir, "user-1", out unreadable));
            Assert.True(unreadable);
        }

        [Fact]
        public void A_claim_records_the_platform_shop_and_the_shop_stops_being_unclaimed()
        {
            LocalShopStore.Create(_dir, "user-1", "بقالة", "grocery", _now);
            var merchant = "9f1c2f5e-1111-4000-8000-000000000000";

            string reason;
            Assert.True(LocalShopStore.TryClaim(_dir, "user-1", merchant, out reason));
            Assert.Null(reason);

            var loaded = LocalShopStore.Load(_dir, "user-1");
            Assert.Equal(merchant, loaded.ClaimedMerchantId);
            Assert.False(loaded.Unclaimed);

            // A retried claim after a lost answer is the same claim, not a second one.
            Assert.True(LocalShopStore.TryClaim(_dir, "user-1", merchant, out reason));
        }

        [Fact]
        public void A_claim_is_not_re_pointable_from_the_device()
        {
            LocalShopStore.Create(_dir, "user-1", "بقالة", "grocery", _now);
            var first = "9f1c2f5e-1111-4000-8000-000000000000";
            var second = "9f1c2f5e-2222-4000-8000-000000000000";
            string reason;
            Assert.True(LocalShopStore.TryClaim(_dir, "user-1", first, out reason));

            Assert.False(LocalShopStore.TryClaim(_dir, "user-1", second, out reason));
            Assert.Equal(LocalShopStore.ClaimAlreadyClaimed, reason);
            Assert.Equal(first, LocalShopStore.Load(_dir, "user-1").ClaimedMerchantId);
        }

        [Fact]
        public void A_claim_that_names_a_local_id_is_refused()
        {
            LocalShopStore.Create(_dir, "user-1", "بقالة", "grocery", _now);

            string reason;
            Assert.False(LocalShopStore.TryClaim(_dir, "user-1", "local-somebody-else", out reason));
            Assert.Equal(LocalShopStore.ClaimNotPlatformId, reason);
            Assert.True(LocalShopStore.Load(_dir, "user-1").Unclaimed);
        }

        [Fact]
        public void A_claim_with_no_local_shop_is_refused()
        {
            string reason;
            Assert.False(LocalShopStore.TryClaim(_dir, "user-1", "9f1c2f5e-1111-4000-8000-000000000000", out reason));
            Assert.Equal(LocalShopStore.ClaimNoShop, reason);
        }

        [Fact]
        public void Saving_over_a_record_leaves_no_temporary_file_behind()
        {
            LocalShopStore.Create(_dir, "user-1", "بقالة", "grocery", _now);
            string reason;
            LocalShopStore.TryClaim(_dir, "user-1", "9f1c2f5e-1111-4000-8000-000000000000", out reason);

            Assert.Empty(Directory.GetFiles(_dir, "*.tmp"));
            Assert.Single(Directory.GetFiles(_dir, "local-shop.json"));
            Assert.NotNull(LocalShopStore.Load(_dir, "user-1"));
        }

        [Fact]
        public void A_shop_with_no_name_or_no_type_is_refused()
        {
            Assert.Throws<ArgumentException>(() => LocalShopStore.Create(_dir, "user-1", "  ", "grocery", _now));
            Assert.Throws<ArgumentException>(() => LocalShopStore.Create(_dir, "user-1", "بقالة", "", _now));
            Assert.Null(LocalShopStore.Load(_dir, "user-1"));
        }

        [Fact]
        public void Forgetting_the_record_leaves_no_shop_behind()
        {
            LocalShopStore.Create(_dir, "user-1", "بقالة", "grocery", _now);

            LocalShopStore.Forget(_dir);

            Assert.Null(LocalShopStore.Load(_dir, "user-1"));
        }
    }
}
