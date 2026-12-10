using System;
using System.IO;
using System.Linq;
using Delwaqty.Pos.Core.Catalog;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The till has to know what a product's price is the price OF, because
    /// products.price is the price of one base unit (704). The local catalog did not
    /// carry it, so the till guessed from the quantity typed - and got both cases wrong:
    /// 2 kg of a kilo product was recorded as a piece sale, and 0.5 of a piece product as
    /// a weight sale.
    /// </summary>
    public class SellingUnitTests
    {
        [Fact]
        public void Weight_Is_The_Only_Kind_Rung_In_Kilos()
        {
            Assert.True(SellingUnit.IsByWeight("weight"));
            foreach (var kind in SellingUnit.Kinds.Where(k => k != "weight"))
                Assert.False(SellingUnit.IsByWeight(kind));
        }

        [Fact]
        public void An_Unknown_Or_Missing_Kind_Is_A_Piece()
        {
            // Asking a cashier for a weight he cannot give is worse than ringing one
            // piece, so an unknown value falls back to the safe answer.
            Assert.False(SellingUnit.IsByWeight(null));
            Assert.False(SellingUnit.IsByWeight(""));
            Assert.False(SellingUnit.IsByWeight("kilogram"));
        }

        [Fact]
        public void The_Local_Catalog_Keeps_The_Base_Unit()
        {
            var dir = Path.Combine(Path.GetTempPath(), "unit-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            var path = Path.Combine(dir, "products.db");
            try
            {
                using (var cache = new RetailCatalogCache(path))
                {
                    cache.Upsert(new RetailProduct
                    {
                        Id = "p-kg", Name = "طماطم", NameAr = "طماطم", Price = 12.50m,
                        BaseUnitKind = "weight",
                    });
                    cache.Upsert(new RetailProduct
                    {
                        Id = "p-pc", Name = "علبة", NameAr = "علبة", Price = 5m,
                        BaseUnitKind = "piece",
                    });
                }

                using (var cache = new RetailCatalogCache(path))
                {
                    var kg = cache.Search("طماطم", 10).Select(h => h.Product).First(p => p.Id == "p-kg");
                    var pc = cache.Search("علبة", 10).Select(h => h.Product).First(p => p.Id == "p-pc");
                    Assert.True(SellingUnit.IsByWeight(kg.BaseUnitKind));
                    Assert.False(SellingUnit.IsByWeight(pc.BaseUnitKind));
                }
            }
            finally
            {
                try { Directory.Delete(dir, true); } catch { }
            }
        }

        [Fact]
        public void A_Product_Written_Without_A_Kind_Reads_Back_As_A_Piece()
        {
            var dir = Path.Combine(Path.GetTempPath(), "unit-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            var path = Path.Combine(dir, "products.db");
            try
            {
                using (var cache = new RetailCatalogCache(path))
                {
                    cache.Upsert(new RetailProduct { Id = "p-old", Name = "قديم", Price = 3m });
                }
                using (var cache = new RetailCatalogCache(path))
                {
                    var p = cache.Search("قديم", 10).Select(h => h.Product).First(x => x.Id == "p-old");
                    Assert.Equal("piece", p.BaseUnitKind);
                }
            }
            finally
            {
                try { Directory.Delete(dir, true); } catch { }
            }
        }

        [Fact]
        public void The_Pull_Carries_The_Base_Unit_When_The_Server_Sends_It()
        {
            // The pull's jsonb (865) does not build base_unit_kind yet. This pins the
            // client half so the day the server adds the field, a kilo product rings in
            // kilos without another change here - and so the absence is visible rather
            // than assumed.
            var dir = Path.Combine(Path.GetTempPath(), "unit-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            var path = Path.Combine(dir, "products.db");
            try
            {
                var pull = "{\"ok\":true,\"products\":[" +
                    "{\"id\":\"p-kg\",\"name\":\"Tomato\",\"name_ar\":\"طماطم\",\"price\":12.5,\"base_unit_kind\":\"weight\"}," +
                    "{\"id\":\"p-pc\",\"name\":\"Box\",\"name_ar\":\"علبة\",\"price\":5}" +
                    "]}";
                using (var cache = new RetailCatalogCache(path))
                {
                    var summary = Delwaqty.Pos.Core.Sync.PullApplier.Apply(pull, cache);
                    Assert.True(summary.Ok);
                    var kg = cache.Search("طماطم", 10).Select(h => h.Product).First(p => p.Id == "p-kg");
                    var pc = cache.Search("علبة", 10).Select(h => h.Product).First(p => p.Id == "p-pc");
                    Assert.True(SellingUnit.IsByWeight(kg.BaseUnitKind));
                    Assert.False(SellingUnit.IsByWeight(pc.BaseUnitKind));
                }
            }
            finally
            {
                try { Directory.Delete(dir, true); } catch { }
            }
        }

        /// <summary>
        /// A till that has been running since before this change already has a products
        /// table without the column, and the constructor adds it. Every other test here
        /// starts from a fresh file, so this one builds the old shape first - the path was
        /// written and never exercised, which is the same as not knowing whether it works.
        /// </summary>
        [Fact]
        public void An_Old_Products_Table_Gains_The_Column_On_Open()
        {
            var dir = Path.Combine(Path.GetTempPath(), "unit-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            var path = Path.Combine(dir, "products.db");
            try
            {
                // The schema as it shipped: no base_unit_kind.
                using (var conn = new Microsoft.Data.Sqlite.SqliteConnection(
                    new Microsoft.Data.Sqlite.SqliteConnectionStringBuilder { DataSource = path, Pooling = false }.ToString()))
                {
                    conn.Open();
                    using (var cmd = conn.CreateCommand())
                    {
                        cmd.CommandText =
                            "CREATE TABLE products (id TEXT PRIMARY KEY, name TEXT, name_ar TEXT," +
                            " price REAL NOT NULL DEFAULT 0, stock REAL, barcode TEXT," +
                            " search_norm TEXT, updated_at TEXT);" +
                            "INSERT INTO products (id, name, name_ar, price, search_norm)" +
                            " VALUES ('p-old', 'Old', 'قديم', 7.5, 'قديم');";
                        cmd.ExecuteNonQuery();
                    }
                }

                using (var cache = new RetailCatalogCache(path))
                {
                    var p = cache.Search("قديم", 10).Select(h => h.Product).First(x => x.Id == "p-old");
                    // The row that existed before the column reads back as a piece, and the
                    // price it already had is untouched.
                    Assert.Equal("piece", p.BaseUnitKind);
                    Assert.Equal(7.5m, p.Price);
                }

                // And the column really is in the file now, not defaulted in memory.
                using (var conn = new Microsoft.Data.Sqlite.SqliteConnection(
                    new Microsoft.Data.Sqlite.SqliteConnectionStringBuilder { DataSource = path, Pooling = false }.ToString()))
                {
                    conn.Open();
                    using (var cmd = conn.CreateCommand())
                    {
                        cmd.CommandText = "PRAGMA table_info(products);";
                        var found = false;
                        using (var r = cmd.ExecuteReader())
                            while (r.Read())
                                if (string.Equals(r.GetString(1), "base_unit_kind", StringComparison.OrdinalIgnoreCase)) found = true;
                        Assert.True(found, "base_unit_kind was not added to an existing products table");
                    }
                }
            }
            finally
            {
                try { Directory.Delete(dir, true); } catch { }
            }
        }
    }
}
