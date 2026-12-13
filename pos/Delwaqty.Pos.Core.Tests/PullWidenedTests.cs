using System.IO;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sync;
using Microsoft.Data.Sqlite;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class PullWidenedTests
    {
        private static string NewPath()
        {
            return Path.Combine(Path.GetTempPath(), "pull-1264-" + System.Guid.NewGuid() + ".db");
        }

        private static string Pull(string productsJson, bool ok = true)
        {
            return "{\"ok\":" + (ok ? "true" : "false") + ",\"server_time\":\"2026-12-09T10:00:00Z\","
                + "\"products\":" + productsJson + ","
                + "\"products_deleted\":[],\"customers\":[],\"debt\":[],\"open_shift\":null,"
                + "\"cursor\":{\"products_since\":\"2026-12-09T10:00:00Z\",\"customers_since\":null,\"ledger_after\":null}}";
        }

        [Fact]
        public void A_Widened_Pull_Fills_The_New_Columns()
        {
            var path = NewPath();
            using (var cache = new RetailCatalogCache(path))
            {
                PullApplier.Apply(Pull("[{\"id\":\"p1\",\"name\":\"Rice\",\"name_ar\":\"أرز\"," +
                    "\"category\":\"بقالة\",\"unit\":\"kg\",\"price\":28.5,\"compare_at_price\":32.0," +
                    "\"stock\":12.5,\"image_url\":\"https://cdn.example.com/rice.jpg\",\"sku\":\"SKU-1\"," +
                    "\"available\":true,\"reorder_level\":5,\"barcode\":\"6220001\"," +
                    "\"updated_at\":\"2026-12-09T09:00:00Z\"}," +
                    "{\"id\":\"p2\",\"name\":\"Salt\",\"name_ar\":\"ملح\",\"unit\":\"pack\"," +
                    "\"price\":5.0,\"available\":false,\"updated_at\":\"2026-12-09T09:00:00Z\"}]"), cache);
            }
            using (var cache = new RetailCatalogCache(path))
            {
                var p = cache.ById("p1");
                Assert.Equal("بقالة", p.Category);
                Assert.Equal("kg", p.Unit);
                Assert.Equal(32.0m, p.CompareAtPrice);
                Assert.Equal("https://cdn.example.com/rice.jpg", p.ImageUrl);
                Assert.Equal("SKU-1", p.Sku);
                Assert.True(p.Available);
                Assert.Equal(12.5m, p.Stock);
                Assert.True(p.UnitRecognised);
                Assert.True(p.SellableAtThisTill);

                // available:false reaches the row as false. A product switched off normally
                // arrives as a removal instead, but the flag is carried rather than implied,
                // so a row that is off is never sold on the strength of a missing key.
                var off = cache.ById("p2");
                Assert.False(off.Available);
                Assert.False(off.SellableAtThisTill);
            }
        }

        [Fact]
        public void A_Pull_From_Before_The_Widened_Payload_Leaves_The_New_Columns_Unset()
        {
            var path = NewPath();
            using (var cache = new RetailCatalogCache(path))
            {
                PullApplier.Apply(Pull("[{\"id\":\"p1\",\"name\":\"Rice\",\"name_ar\":\"أرز\"," +
                    "\"price\":28.5,\"stock\":40,\"reorder_level\":5,\"barcode\":\"6220001\"," +
                    "\"updated_at\":\"2026-12-09T09:00:00Z\"}]"), cache);
            }
            using (var cache = new RetailCatalogCache(path))
            {
                var p = cache.ById("p1");
                Assert.Null(p.Unit);
                Assert.Null(p.Category);
                Assert.Null(p.Sku);
                Assert.Null(p.ImageUrl);
                Assert.Null(p.CompareAtPrice);
                Assert.True(p.Available);          // absent means sellable, not hidden
                Assert.True(p.UnitRecognised);     // no unit from the server means a piece
                Assert.True(p.SellableAtThisTill);
            }
        }

        [Fact]
        public void An_Unknown_Unit_Makes_The_Product_Unsellable_And_Keeps_It_Off_The_Till()
        {
            var path = NewPath();
            using (var cache = new RetailCatalogCache(path))
            {
                PullApplier.Apply(Pull("[{\"id\":\"p1\",\"name\":\"Rope\",\"name_ar\":\"حبل\"," +
                    "\"unit\":\"dozen\",\"price\":28.5,\"stock\":40,\"barcode\":\"6220001\"," +
                    "\"updated_at\":\"2026-12-09T09:00:00Z\"}]"), cache);

                var p = cache.ById("p1");
                Assert.Equal("dozen", p.Unit);
                Assert.False(p.UnitRecognised);
                Assert.False(p.SellableAtThisTill);
                // The row is still in the catalogue - an import must be able to match it and a
                // later build must be able to sell it - but this till does not offer it.
                Assert.Single(cache.All());
                Assert.Empty(cache.Search("حبل", 10));
                Assert.Empty(cache.Search("6220001", 10));
            }
        }

        [Fact]
        public void The_Unit_Is_Read_Case_Insensitively_And_A_Blank_One_Is_No_Unit()
        {
            var path = NewPath();
            using (var cache = new RetailCatalogCache(path))
            {
                PullApplier.Apply(Pull("[{\"id\":\"p1\",\"name\":\"Rice\",\"unit\":\" Kg \",\"price\":1}," +
                    "{\"id\":\"p2\",\"name\":\"Salt\",\"unit\":\"   \",\"price\":1}]"), cache);
                Assert.Equal("kg", cache.ById("p1").Unit);
                Assert.True(cache.ById("p1").UnitRecognised);
                Assert.Null(cache.ById("p2").Unit);
                Assert.True(cache.ById("p2").UnitRecognised);
            }
        }

        [Fact]
        public void A_Cache_Database_From_Before_1264_Gains_The_Columns_When_It_Is_Opened()
        {
            var path = NewPath();
            // The exact table the till created before 1264 - no category, unit, compare_at_price,
            // image_url, sku or available column - with one product in it.
            using (var db = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = path, Pooling = false }.ToString()))
            {
                db.Open();
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText =
                        "CREATE TABLE products (id TEXT PRIMARY KEY, name TEXT, name_ar TEXT," +
                        " price REAL NOT NULL DEFAULT 0, stock REAL, barcode TEXT, search_norm TEXT," +
                        " updated_at TEXT);" +
                        "INSERT INTO products (id, name, name_ar, price, stock, barcode, search_norm, updated_at)" +
                        " VALUES ('old1','Rice','أرز',28.5,40,'6220001','ارز',NULL);";
                    cmd.ExecuteNonQuery();
                }
            }

            using (var cache = new RetailCatalogCache(path))
            {
                var old = cache.ById("old1");
                Assert.Equal("أرز", old.NameAr);
                Assert.Null(old.Unit);
                Assert.True(old.SellableAtThisTill);

                // and the widened row round-trips through the upgraded table
                cache.Upsert(new RetailProduct
                {
                    Id = "p2", Name = "Rope", NameAr = "حبل", Price = 10m, Unit = "kg",
                    Category = "أدوات", Sku = "SKU-9", Available = false,
                });
                var p = cache.ById("p2");
                Assert.Equal("kg", p.Unit);
                Assert.Equal("أدوات", p.Category);
                Assert.Equal("SKU-9", p.Sku);
                Assert.False(p.Available);
                Assert.False(p.SellableAtThisTill);
            }
        }
    }
}
