using System.IO;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sync;
using Microsoft.Data.Sqlite;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// 1355: the pull carries the pharmacy-license verdict and the medicine
    /// flag together. A medicine row sells only while the verdict in the
    /// same pull approves it; when the proof stops holding the row is kept,
    /// flagged unavailable and named — never silently deleted, never left
    /// sellable.
    /// </summary>
    public class PharmacyLicensePullTests
    {
        private static string NewPath()
        {
            return Path.Combine(Path.GetTempPath(),
                "pull-1355-" + System.Guid.NewGuid().ToString("N") + ".db");
        }

        private static string Pull(string productsJson, string licenseJson, string deletedJson = "[]")
        {
            return "{\"ok\":true,\"server_time\":\"2026-12-12T10:00:00Z\","
                + "\"pharmacy_license\":" + licenseJson + ","
                + "\"products\":" + productsJson + ","
                + "\"products_deleted\":" + deletedJson + ","
                + "\"customers\":[],\"debt\":[],\"open_shift\":null,"
                + "\"cursor\":{\"products_since\":\"2026-12-12T10:00:00Z\","
                + "\"customers_since\":null,\"ledger_after\":null}}";
        }

        private const string Approved =
            "{\"status\":\"approved\",\"approved\":true,\"expires_at\":\"2027-06-01\"}";
        private const string Revoked =
            "{\"status\":\"revoked\",\"approved\":false,\"expires_at\":null}";
        private const string MedicineProduct =
            "[{\"id\":\"p1\",\"name\":\"Cough syrup\",\"name_ar\":\"دواء كحة\","
            + "\"price\":40,\"stock\":5,\"available\":true,\"is_medicine\":true,"
            + "\"updated_at\":\"2026-12-12T09:00:00Z\"}]";

        [Fact]
        public void An_Approved_License_Lets_The_Medicine_Row_Sell_And_Persists()
        {
            var path = NewPath();
            try
            {
                using (var cache = new RetailCatalogCache(path))
                {
                    var summary = PullApplier.Apply(Pull(MedicineProduct, Approved), cache);
                    Assert.NotNull(summary.PharmacyLicense);
                    Assert.True(summary.PharmacyLicense.Approved);
                    var p = cache.ById("p1");
                    Assert.True(p.IsMedicine);
                    Assert.True(p.Available);
                    Assert.True(p.SellableAtThisTill);
                }
                using (var cache = new RetailCatalogCache(path))
                {
                    var p = cache.ById("p1");
                    Assert.True(p.IsMedicine);
                    Assert.True(p.Available);
                }
            }
            finally { SqliteConnection.ClearAllPools(); if (File.Exists(path)) File.Delete(path); }
        }

        [Fact]
        public void Without_The_License_The_Medicine_Row_Lands_Unavailable()
        {
            var path = NewPath();
            try
            {
                using (var cache = new RetailCatalogCache(path))
                {
                    PullApplier.Apply(Pull(MedicineProduct, Revoked), cache);
                    var p = cache.ById("p1");
                    Assert.True(p.IsMedicine);
                    Assert.False(p.Available);
                    Assert.False(p.SellableAtThisTill);
                }
            }
            finally { SqliteConnection.ClearAllPools(); if (File.Exists(path)) File.Delete(path); }
        }

        [Fact]
        public void A_Revocation_Tombstone_Keeps_The_Row_Flagged_And_Names_It()
        {
            var path = NewPath();
            try
            {
                using (var cache = new RetailCatalogCache(path))
                {
                    PullApplier.Apply(Pull(MedicineProduct, Approved), cache);
                    var summary = PullApplier.Apply(
                        Pull("[]", Revoked, "[{\"id\":\"p1\"}]"), cache);
                    var p = cache.ById("p1");
                    Assert.NotNull(p);
                    Assert.True(p.IsMedicine);
                    Assert.False(p.Available);
                    Assert.Contains(summary.Removed, r => r.StartsWith("p1"));
                    Assert.DoesNotContain("p1", summary.Tombstoned);
                }
            }
            finally { SqliteConnection.ClearAllPools(); if (File.Exists(path)) File.Delete(path); }
        }

        [Fact]
        public void A_Full_Pull_Without_The_License_Keeps_The_Medicine_Row_Flagged()
        {
            var path = NewPath();
            try
            {
                using (var cache = new RetailCatalogCache(path))
                {
                    PullApplier.Apply(Pull(MedicineProduct, Approved), cache);
                    var grocery = "[{\"id\":\"p2\",\"name\":\"Rice\",\"name_ar\":\"أرز\","
                        + "\"price\":28.5,\"stock\":40,\"available\":true,"
                        + "\"updated_at\":\"2026-12-12T09:30:00Z\"}]";
                    var summary = PullApplier.Apply(Pull(grocery, Revoked), cache, fullPull: true);
                    var p = cache.ById("p1");
                    Assert.NotNull(p);
                    Assert.False(p.Available);
                    Assert.Contains(summary.Removed, r => r.StartsWith("p1"));
                    Assert.True(cache.ById("p2").Available);
                }
            }
            finally { SqliteConnection.ClearAllPools(); if (File.Exists(path)) File.Delete(path); }
        }
    }
}
