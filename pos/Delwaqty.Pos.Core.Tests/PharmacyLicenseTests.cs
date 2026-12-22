using System;
using System.IO;
using System.Net.Http;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Microsoft.Data.Sqlite;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// 1355: the till's pharmacy-license verdict fails closed. A proof that
    /// is missing, waiting, revoked, expired, or verified too long ago is
    /// not a license, and a till clock set backwards cannot keep one fresh.
    /// </summary>
    public class PharmacyLicenseTests
    {
        private static readonly DateTimeOffset Now =
            new DateTimeOffset(2026, 12, 12, 12, 0, 0, TimeSpan.Zero);

        private static PharmacyLicenseState Approved(DateTimeOffset verifiedAt, DateTime? expires = null)
        {
            return new PharmacyLicenseState
            {
                Status = "approved",
                Approved = true,
                ExpiresOn = expires,
                LastVerifiedAt = verifiedAt,
            };
        }

        [Fact]
        public void A_Fresh_Approved_Proof_Is_A_License()
        {
            Assert.True(Approved(Now).IsLicensed(Now));
            Assert.True(Approved(Now.AddHours(-23)).IsLicensed(Now));
            Assert.True(Approved(Now.AddHours(-24)).IsLicensed(Now));
        }

        [Fact]
        public void Anything_But_Approved_Is_Not_A_License()
        {
            var s = Approved(Now);
            s.Status = "submitted";
            Assert.False(s.IsLicensed(Now));
            s = Approved(Now);
            s.Status = "revoked";
            Assert.False(s.IsLicensed(Now));
            s = Approved(Now);
            s.Approved = false;
            Assert.False(s.IsLicensed(Now));
            s = Approved(Now);
            s.Status = null;
            Assert.False(s.IsLicensed(Now));
        }

        [Fact]
        public void An_Expired_Proof_Closes_The_Gate_The_Day_After_Expiry()
        {
            Assert.True(Approved(Now, new DateTime(2026, 12, 12)).IsLicensed(Now));
            Assert.False(Approved(Now, new DateTime(2026, 12, 11)).IsLicensed(Now));
        }

        [Fact]
        public void A_Stale_Verification_Closes_The_Gate()
        {
            Assert.False(Approved(Now.AddHours(-24).AddMinutes(-1)).IsLicensed(Now));
            Assert.False(Approved(default(DateTimeOffset)).IsLicensed(Now));
        }

        [Fact]
        public void A_Till_Clock_Set_Backwards_Cannot_Keep_A_Proof_Fresh()
        {
            // The verdict was verified two hours "from now" by this till's
            // clock: the clock is wrong, and a wrong clock fails closed.
            Assert.False(Approved(Now.AddHours(2)).IsLicensed(Now));
            Assert.True(Approved(Now.AddMinutes(30)).IsLicensed(Now));
        }

        [Theory]
        [InlineData("pharmacy", true, false)]
        [InlineData("pharmacy", false, true)]
        [InlineData("Pharmacy", false, true)]
        [InlineData("grocery", false, false)]
        [InlineData("grocery", true, false)]
        [InlineData(null, false, false)]
        public void The_Publish_Sweep_Blocks_Only_An_Unlicensed_Pharmacy(
            string shopType, bool licensed, bool blocked)
        {
            // 1355 defect: the publish sweep early-returned on the shop
            // type alone, so a licensed pharmacy (approval itself sets
            // type='pharmacy') could never publish through the sweep.
            // The gate is the license verdict, not the type.
            Assert.Equal(blocked, PharmacyPublishGate.SweepBlocked(shopType, licensed));
        }

        [Fact]
        public async System.Threading.Tasks.Task The_Sweep_Provider_Reads_The_Stored_Verdict_And_Gates_The_Publish()
        {
            // The sweep's wiring end to end, minus the window: the
            // verdict stored in pos.db decides what the creator the
            // sweep builds may publish. Approved: a flagged medicine
            // publishes. Revoked: the same publish is a named refusal
            // and nothing is posted. No file: not licensed.
            var path = Path.Combine(Path.GetTempPath(),
                "pharm-sweep-" + Guid.NewGuid().ToString("N") + ".db");
            try
            {
                Assert.False(PharmacyPublishGate.LicensedFromFile(path, "m-1"));
                using (var db = new SqliteConnection("Data Source=" + path))
                {
                    db.Open();
                    var store = new PharmacyLicenseStore(db);
                    store.Save("m-1", Approved(DateTimeOffset.UtcNow, new DateTime(2027, 6, 1)));
                }
                SqliteConnection.ClearAllPools();
                Assert.True(PharmacyPublishGate.LicensedFromFile(path, "m-1"));
                Assert.False(PharmacyPublishGate.LicensedFromFile(path, "m-2"));

                var stub = new StubHandler().Ok("[{\"id\":\"p-30\"}]");
                var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
                var product = new RetailProduct
                {
                    Id = "local-30", Name = "Item", NameAr = "صنف عام", Price = 10m,
                    Stock = 3m, Category = "بقالة", IsMedicine = true,
                };
                var licensedCreator = new ProductCreator(client, "m-1")
                {
                    PharmacyLicensedProvider =
                        () => PharmacyPublishGate.LicensedFromFile(path, "m-1"),
                };
                Assert.Equal("p-30", await licensedCreator.CreateAsync(null, product));
                Assert.Contains("\"is_medicine\":true", stub.Requests[0].Body);

                using (var db = new SqliteConnection("Data Source=" + path))
                {
                    db.Open();
                    var store = new PharmacyLicenseStore(db, createSchema: false);
                    var revoked = Approved(DateTimeOffset.UtcNow);
                    revoked.Status = "revoked";
                    revoked.Approved = false;
                    store.Save("m-1", revoked);
                }
                SqliteConnection.ClearAllPools();
                Assert.False(PharmacyPublishGate.LicensedFromFile(path, "m-1"));
                await Assert.ThrowsAsync<PublishRefusalException>(
                    () => licensedCreator.CreateAsync(null, product));
                Assert.Single(stub.Requests);
            }
            finally
            {
                SqliteConnection.ClearAllPools();
                if (File.Exists(path)) File.Delete(path);
            }
        }

        [Fact]
        public void The_Store_Keeps_The_Verdict_Per_Merchant()
        {
            var path = Path.Combine(Path.GetTempPath(),
                "pharm-lic-" + Guid.NewGuid().ToString("N") + ".db");
            try
            {
                using (var db = new SqliteConnection("Data Source=" + path))
                {
                    db.Open();
                    var store = new PharmacyLicenseStore(db);
                    Assert.Null(store.Read("m-1"));
                    store.Save("m-1", Approved(Now, new DateTime(2027, 6, 1)));
                    var read = store.Read("m-1");
                    Assert.NotNull(read);
                    Assert.Equal("approved", read.Status);
                    Assert.True(read.Approved);
                    Assert.Equal(new DateTime(2027, 6, 1), read.ExpiresOn);
                    Assert.Equal(Now, read.LastVerifiedAt);
                    Assert.True(read.IsLicensed(Now));
                    // Another shop inherits nothing.
                    Assert.Null(store.Read("m-2"));
                    store.Clear("m-1");
                    Assert.Null(store.Read("m-1"));
                }
            }
            finally
            {
                SqliteConnection.ClearAllPools();
                if (File.Exists(path)) File.Delete(path);
            }
        }
    }
}
