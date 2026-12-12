using System;
using System.IO;
using Delwaqty.Pos.Core.Licensing;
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
