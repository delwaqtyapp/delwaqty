using System.IO;
using System.Linq;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class RetailCatalogTests
    {
        private static RetailCatalogCache NewCache(out string path)
        {
            path = Path.Combine(Path.GetTempPath(), "retail-test-" + System.Guid.NewGuid() + ".db");
            var c = new RetailCatalogCache(path);
            c.Upsert(new RetailProduct
            {
                Id = "p1", Name = "Rice 5kg", NameAr = "أرز ٥ كيلو",
                Price = 120, Stock = 40, Barcode = "6220001",
            });
            c.Upsert(new RetailProduct
            {
                Id = "p2", Name = "Sugar 1kg", NameAr = "سكر ١ كيلو",
                Price = 27.5m, Stock = 100,
            });
            c.Upsert(new RetailProduct
            {
                Id = "p3", Name = "Cooking Oil 1L", NameAr = "زيت طعام ١ لتر",
                Price = 85, Stock = 60,
            });
            c.Upsert(new RetailProduct
            {
                Id = "p4", Name = "Dettol Soap", NameAr = "ديتول صابون",
                Price = 32, Stock = 80,
            });
            return c;
        }

        [Fact]
        public void Barcode_Exact_Match_Wins()
        {
            var cache = NewCache(out var path);
            try
            {
                var hits = cache.Search("6220001", 10);
                Assert.NotEmpty(hits);
                Assert.Equal("p1", hits[0].Product.Id);
                Assert.Equal(1.0, hits[0].Score);
            }
            finally { cache.Dispose(); Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(path); }
        }

        [Fact]
        public void Arabic_Alef_Variants_Match()
        {
            var cache = NewCache(out var path);
            try
            {
                // أرز stored with alef-madda; query with plain alef must still hit.
                var hits = cache.Search("ارز", 10);
                Assert.NotEmpty(hits);
                Assert.Equal("p1", hits[0].Product.Id);
            }
            finally { cache.Dispose(); Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(path); }
        }

        [Fact]
        public void Spelling_Variant_Falls_Back_To_Similarity()
        {
            var cache = NewCache(out var path);
            try
            {
                // ديتولل (doubled lam) should still find ديتول via trigram fallback.
                var hits = cache.Search("ديتولل", 10);
                Assert.NotEmpty(hits);
                Assert.Equal("p4", hits[0].Product.Id);
            }
            finally { cache.Dispose(); Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(path); }
        }

        [Fact]
        public void Pull_Applier_Upserts_Products_And_Is_Idempotent()
        {
            var path = Path.Combine(Path.GetTempPath(), "retail-pull-" + System.Guid.NewGuid() + ".db");
            var cache = new RetailCatalogCache(path);
            try
            {
                var payload = "{\"ok\":true,\"server_time\":\"2026-11-22T01:00:00Z\"," +
                    "\"products\":[" +
                    "{\"id\":\"a\",\"name\":\"Tea\",\"name_ar\":\"شاي\",\"price\":40,\"stock\":25,\"barcode\":\"111\",\"updated_at\":\"2026-11-21T00:00:00Z\"}," +
                    "{\"id\":\"b\",\"name\":\"Coffee\",\"name_ar\":\"قهوة\",\"price\":95,\"stock\":10,\"barcode\":null,\"updated_at\":\"2026-11-21T00:00:00Z\"}]," +
                    "\"customers\":[{\"id\":\"c1\",\"name\":\"أم محمد\",\"phone\":\"0100\",\"balance\":150.5}]," +
                    "\"open_shift\":{\"id\":\"s1\",\"opened_at\":\"2026-11-22T00:30:00Z\",\"opening_float\":500}}";

                var first = PullApplier.Apply(payload, cache);
                Assert.Equal(2, first.Products);
                Assert.Equal(1, first.Customers);
                Assert.Equal("s1", first.OpenShiftId);
                // The float has to come with the id. A till that closed this shift
                // locally cleared its own float when it queued the close, so an adoption
                // that restores only the id reconciles against zero - a false short by
                // the float - and the next close carries opening_float 0.
                Assert.Equal(500m, first.OpenShiftFloat);
                Assert.Equal(150.5m, first.CustomerList[0].Balance);
                Assert.Equal(2, cache.Count());

                // Re-apply with a price change: same rows, updated price, no dupes.
                var updated = payload.Replace("\"price\":40", "\"price\":45");
                var second = PullApplier.Apply(updated, cache);
                Assert.Equal(2, second.Products);
                Assert.Equal(2, cache.Count());
                Assert.Equal(45m, cache.ById("a").Price);
            }
            finally { cache.Dispose(); Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(path); }
        }

        [Fact]
        public void A_Live_Product_In_The_Same_Response_Outranks_Its_Old_Tombstone()
        {
            // A hard-deleted product restored under the same id arrives twice in one
            // response: live in products, and its old row in products_deleted. The
            // applier upserted first and deleted second, so the restored product was
            // removed again - and it stayed gone, because the tombstone was already
            // behind the cursor. A full pull after a restart carried the same pair.
            var path = Path.Combine(Path.GetTempPath(), "retail-restore-" + System.Guid.NewGuid() + ".db");
            var cache = new RetailCatalogCache(path);
            try
            {
                var s = PullApplier.Apply(
                    "{\"ok\":true,\"products\":[" + Prod("a", "Tea") + "]," +
                    "\"products_deleted\":[{\"id\":\"a\",\"deleted_at\":\"2026-11-20T10:00:00Z\"}]}",
                    cache, true);
                Assert.NotNull(cache.ById("a"));
                Assert.Empty(s.Tombstoned);
            }
            finally { cache.Dispose(); Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(path); }
        }

        [Fact]
        public void Pull_Applier_Tolerates_Empty_Payload()
        {
            var path = Path.Combine(Path.GetTempPath(), "retail-empty-" + System.Guid.NewGuid() + ".db");
            var cache = new RetailCatalogCache(path);
            try
            {
                var s = PullApplier.Apply(
                    "{\"ok\":true,\"server_time\":\"2026-11-22T01:00:00Z\",\"products\":[],\"customers\":[],\"open_shift\":null}",
                    cache);
                Assert.Equal(0, s.Products);
                Assert.Equal(0, s.Customers);
                Assert.Null(s.OpenShiftId);
            }
            finally { cache.Dispose(); Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(path); }
        }

        // 858: a product the server stops returning must stop being sellable at the till,
        // and a bad pull must never empty the catalogue.
        [Fact]
        public void A_Fractional_Stock_Arrives_From_The_Server_As_A_String()
        {
            // A shop selling by weight stocks 0.125 kg. The pull read every decimal through the
            // money parser, whose two decimals dropped the figure to null, so the till kept
            // whatever stock it had and never learned the real one.
            var path = Path.Combine(Path.GetTempPath(), "retail-stock-" + System.Guid.NewGuid() + ".db");
            var cache = new RetailCatalogCache(path);
            try
            {
                var payload = "{\"ok\":true,\"products\":[{\"id\":\"w\",\"name\":\"Rice\",\"price\":10," +
                              "\"stock\":\"0.125\",\"updated_at\":\"2026-12-08T00:00:00Z\"}]}";
                PullApplier.Apply(payload, cache);
                Assert.Equal(0.125m, cache.ById("w").Stock.GetValueOrDefault());
            }
            finally { cache.Dispose(); Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(path); }
        }

        private static string Prod(string id, string name)
        {
            return "{\"id\":\"" + id + "\",\"name\":\"" + name + "\",\"name_ar\":null,\"price\":10,\"stock\":5,\"barcode\":null,\"updated_at\":\"2026-12-05T00:00:00Z\"}";
        }

        private static RetailCatalogCache Seeded(string path)
        {
            var cache = new RetailCatalogCache(path);
            cache.Upsert(new RetailProduct { Id = "a", Name = "Tea", Price = 10m });
            cache.Upsert(new RetailProduct { Id = "b", Name = "Hidden", Price = 10m });
            cache.Upsert(new RetailProduct { Id = "local-item-9", Name = "Offline item", Price = 7m });
            return cache;
        }

        [Fact]
        public void Full_Pull_Removes_Server_Products_It_No_Longer_Returns_And_Keeps_Local_Ids()
        {
            var path = Path.Combine(Path.GetTempPath(), "retail-858a-" + System.Guid.NewGuid() + ".db");
            var cache = Seeded(path);
            try
            {
                var s = PullApplier.Apply("{\"ok\":true,\"products\":[" + Prod("a", "Tea") + "]}", cache, true);
                Assert.Null(cache.ById("b"));
                Assert.NotNull(cache.ById("a"));
                Assert.NotNull(cache.ById("local-item-9"));
                Assert.Single(s.Removed);
                Assert.Contains("Hidden", s.Removed[0]);
                Assert.Null(s.Warning);
            }
            finally { cache.Dispose(); Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(path); }
        }

        [Fact]
        public void Empty_Full_Pull_Removes_Nothing_And_Warns()
        {
            var path = Path.Combine(Path.GetTempPath(), "retail-858b-" + System.Guid.NewGuid() + ".db");
            var cache = Seeded(path);
            try
            {
                var s = PullApplier.Apply("{\"ok\":true,\"products\":[]}", cache, true);
                Assert.Equal(3, cache.Count());
                Assert.Empty(s.Removed);
                Assert.NotNull(s.Warning);
            }
            finally { cache.Dispose(); Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(path); }
        }

        [Fact]
        public void A_Tombstone_Drops_The_Product_And_The_Cursor_Is_Only_Trusted_On_Ok()
        {
            var path = Path.Combine(Path.GetTempPath(), "retail-857-" + System.Guid.NewGuid() + ".db");
            var cache = Seeded(path);
            try
            {
                var s = PullApplier.Apply(
                    "{\"ok\":true,\"products\":[],\"products_deleted\":[{\"id\":\"b\",\"deleted_at\":\"2026-12-05T19:00:00Z\"}]," +
                    "\"cursor\":{\"products_since\":\"2026-12-05T19:00:00Z\",\"customers_since\":\"2026-12-05T18:00:00Z\",\"ledger_after\":7}}",
                    cache, false);
                // The tombstone is the only way a hard-deleted product reaches the till.
                Assert.Null(cache.ById("b"));
                Assert.Single(s.Tombstoned);
                // A changed-since pull removes nothing by absence, tombstone or not.
                Assert.Empty(s.Removed);
                Assert.True(s.Ok);
                Assert.Equal("2026-12-05T19:00:00Z", s.Cursor.ProductsSince);
                Assert.Equal("2026-12-05T18:00:00Z", s.Cursor.CustomersSince);
                Assert.Equal(7L, s.Cursor.LedgerAfter.Value);

                // ok:false still carries a cursor in this payload on purpose: a till that
                // saved it would skip a window it never applied.
                var bad = PullApplier.Apply(
                    "{\"ok\":false,\"products\":[],\"cursor\":{\"products_since\":\"2030-01-01T00:00:00Z\"}}", cache, false);
                Assert.False(bad.Ok);
            }
            finally { cache.Dispose(); Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(path); }
        }

        [Fact]
        public void Partial_Or_Failed_Or_Cursor_Pulls_Never_Reconcile()
        {
            var path = Path.Combine(Path.GetTempPath(), "retail-858c-" + System.Guid.NewGuid() + ".db");
            var cache = Seeded(path);
            try
            {
                var one = "\"products\":[" + Prod("a", "Tea") + "]";
                // Not a full pull (a cursor was sent): a missing id means "unchanged", not "deleted".
                PullApplier.Apply("{\"ok\":true," + one + "}", cache, false);
                // ok missing, ok false, and no products array: all treated as not trustworthy.
                PullApplier.Apply("{" + one + "}", cache, true);
                PullApplier.Apply("{\"ok\":false," + one + "}", cache, true);
                PullApplier.Apply("{\"ok\":true}", cache, true);
                Assert.Equal(3, cache.Count());
                Assert.NotNull(cache.ById("b"));
            }
            finally { cache.Dispose(); Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(path); }
        }
    }
}
