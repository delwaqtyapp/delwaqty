using System;
using System.IO;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Import;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The import writes this device first (a created row is published by the
    /// launch sweep, an update stays local until its push), and every
    /// launch starts with a full sync pull. These tests are the defect that
    /// combination caused: a merchant imported five hundred products, sold
    /// from them, restarted, synced - and the new products were deleted and
    /// the edits to existing ones reverted to the server's older values,
    /// silently. Imported goods must survive the pull, across a restart,
    /// and the pull must name what it kept.
    /// </summary>
    public class ImportSurvivesPullTests : IDisposable
    {
        private const string Header =
            "barcode,name_ar,name_en,category,unit,price,compare_at_price,stock,image,sku,available";

        private readonly string _path =
            Path.Combine(Path.GetTempPath(), "import-survives-" + Guid.NewGuid().ToString("N") + ".db");

        public void Dispose()
        {
            try { File.Delete(_path); } catch { }
        }

        private static string Csv(params string[] rows)
        {
            var text = Header + "\r\n";
            foreach (var r in rows) text += r + "\r\n";
            return text;
        }

        /// <summary>The shop as the server knows it: tea at 10, in stock, sellable.</summary>
        private static void SeedServerTea(RetailCatalogCache cache)
        {
            cache.Upsert(new RetailProduct
            {
                Id = "srv-tea", Name = "Tea", NameAr = "شاي", Price = 10m, Stock = 5m,
                Barcode = "6221000001", Unit = "piece", Available = true,
            });
        }

        private static string ServerProduct(string id, string name, string barcode, decimal price,
            decimal stock = 5m)
        {
            return "{\"id\":\"" + id + "\",\"name\":\"" + name + "\",\"name_ar\":null,\"price\":" +
                   price.ToString(System.Globalization.CultureInfo.InvariantCulture) +
                   ",\"stock\":" +
                   stock.ToString(System.Globalization.CultureInfo.InvariantCulture) +
                   ",\"barcode\":\"" + barcode +
                   "\",\"unit\":\"piece\",\"available\":true,\"updated_at\":\"2026-12-11T00:00:00Z\"}";
        }

        /// <summary>Import: tea repriced/restocked/closed by the file, tomato brand new.</summary>
        private static void ImportTeaEditAndTomato(RetailCatalogCache cache)
        {
            var sink = new LocalCatalogImportSink(cache);
            var text = Csv(
                "6221000001,شاي,Tea,بقالة,kg,12.50,,40,,,0",
                "6221000002,طماطم,Tomato,خضروات,kg,9.00,,60,,,1");
            var preview = CatalogImportRunner.Preview(text, sink.ReadAll(), null);
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.True(result.Applied);
            Assert.Equal(1, result.Created);
        }

        [Fact]
        public void Imported_Goods_And_Edits_Survive_A_Full_Pull_And_A_Restart()
        {
            using (var cache = new RetailCatalogCache(_path))
            {
                SeedServerTea(cache);
                ImportTeaEditAndTomato(cache);

                var tomato = cache.All().Find(p => p.Barcode == "6221000002");
                Assert.NotNull(tomato);
                // The prefix is what a full pull never removes.
                Assert.StartsWith("local-", tomato.Id);

                // Restart sync: the server still holds the old tea and has
                // never heard of the tomato.
                var pull = "{\"ok\":true,\"products\":[" +
                           ServerProduct("srv-tea", "Tea", "6221000001", 10m) + "," +
                           ServerProduct("srv-coffee", "Coffee", "6221000003", 95m) + "]}";
                var summary = PullApplier.Apply(pull, cache, true);

                var tea = cache.ById("srv-tea");
                Assert.NotNull(tea);
                Assert.Equal(12.5m, tea.Price);       // not reverted to 10
                Assert.Equal(40m, tea.Stock.Value);   // not reverted to 5
                Assert.False(tea.Available);          // the file closed it; still closed
                Assert.Equal("kg", tea.Unit);
                Assert.NotNull(cache.ById(tomato.Id)); // not deleted
                Assert.NotEmpty(summary.KeptLocalEdits); // and the pull says what it kept
                Assert.Empty(summary.Removed);
            }

            // A real restart: reopen the same file and pull a catalogue that
            // does not return the tea at all (unavailable on the server).
            using (var cache = new RetailCatalogCache(_path))
            {
                var pull = "{\"ok\":true,\"products\":[" +
                           ServerProduct("srv-coffee", "Coffee", "6221000003", 95m) + "]}";
                var summary = PullApplier.Apply(pull, cache, true);

                var tea = cache.ById("srv-tea");
                Assert.NotNull(tea);
                Assert.Equal(12.5m, tea.Price);
                Assert.False(tea.Available);
                Assert.NotNull(cache.All().Find(p => p.Barcode == "6221000002"));
                Assert.NotEmpty(summary.KeptLocalEdits);
            }
        }

        [Fact]
        public void A_Tombstone_Does_Not_Delete_An_Import_Edited_Product()
        {
            using (var cache = new RetailCatalogCache(_path))
            {
                SeedServerTea(cache);
                ImportTeaEditAndTomato(cache);

                var pull = "{\"ok\":true,\"products\":[" +
                           ServerProduct("srv-coffee", "Coffee", "6221000003", 95m) +
                           "],\"products_deleted\":[{\"id\":\"srv-tea\",\"deleted_at\":\"2026-12-11T01:00:00Z\"}]}";
                var summary = PullApplier.Apply(pull, cache, true);

                var tea = cache.ById("srv-tea");
                Assert.NotNull(tea);
                Assert.Equal(12.5m, tea.Price);
                Assert.DoesNotContain("srv-tea", summary.Tombstoned);
                // Named once: the tombstone and the full-pull removal sweep
                // both meet this row, and the screen's count must not double.
                Assert.Single(summary.KeptLocalEdits);
            }
        }

        [Fact]
        public void A_Product_The_Import_Never_Touched_Still_Follows_The_Server()
        {
            // The protection is for imported edits, not a freeze on the whole
            // catalogue: a server price change still lands, and a product the
            // server stops returning is still removed (858).
            using (var cache = new RetailCatalogCache(_path))
            {
                SeedServerTea(cache);
                cache.Upsert(new RetailProduct { Id = "srv-old", Name = "Old", Price = 1m });

                var pull = "{\"ok\":true,\"products\":[" +
                           ServerProduct("srv-tea", "Tea", "6221000001", 45m) + "]}";
                var summary = PullApplier.Apply(pull, cache, true);

                Assert.Equal(45m, cache.ById("srv-tea").Price);
                Assert.Null(cache.ById("srv-old"));
                Assert.Single(summary.Removed);
                Assert.Empty(summary.KeptLocalEdits);
            }
        }

        [Fact]
        public void An_Installed_Tills_Catalogue_Gains_The_Override_Column_On_Open()
        {
            // A till installed before this change has a products table with no
            // import_override column; opening it must add the column, not fail
            // or lose the catalogue.
            using (var db = new Microsoft.Data.Sqlite.SqliteConnection(
                       "Data Source=" + _path + ";Pooling=False"))
            {
                db.Open();
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText =
                        "CREATE TABLE products (id TEXT PRIMARY KEY, name TEXT, name_ar TEXT," +
                        " price REAL NOT NULL DEFAULT 0, stock REAL, barcode TEXT," +
                        " search_norm TEXT, updated_at TEXT, category TEXT, unit TEXT," +
                        " compare_at_price REAL, image_url TEXT, sku TEXT," +
                        " available INTEGER NOT NULL DEFAULT 1);" +
                        "INSERT INTO products (id, name, price) VALUES ('srv-tea', 'Tea', 10);";
                    cmd.ExecuteNonQuery();
                }
            }

            using (var cache = new RetailCatalogCache(_path))
            {
                var tea = cache.ById("srv-tea");
                Assert.NotNull(tea);
                Assert.Equal(10m, tea.Price);
                tea.ImportOverride = "{\"price\":12.5}";
                cache.Upsert(tea);
                Assert.Equal("{\"price\":12.5}", cache.ById("srv-tea").ImportOverride);
            }
        }
        [Fact]
        public async Task Publishing_An_Imported_Product_Clears_Its_Import_Override()
        {
            using (var cache = new RetailCatalogCache(_path))
            {
                SeedServerTea(cache);
                ImportTeaEditAndTomato(cache);
                var tomato = cache.All().Find(p => p.Barcode == "6221000002");
                var localId = tomato.Id;
                Assert.NotNull(tomato.ImportOverride);

                // The launch sweep (#1848) publishes the created row with
                // every field (kg, available) and re-keys it; that publish
                // is the push the override waits for, so it must clear -
                // otherwise every later pull re-applies the imported values
                // over the server's.
                var result = await LocalDataAdoption.PublishProductsWithReportAsync(
                    cache, new[] { tomato }, p => Task.FromResult("srv-tomato"));
                Assert.Equal(1, result.Published);
                Assert.Null(cache.ById(localId));
                var published = cache.ById("srv-tomato");
                Assert.NotNull(published);
                Assert.Null(published.ImportOverride);
                Assert.Equal("kg", published.Unit);
                Assert.True(published.Available);

                // The server is the truth now: a later price change there
                // is not reverted to the imported 9.00.
                var pull = "{\"ok\":true,\"products\":[" +
                           ServerProduct("srv-tomato", "Tomato", "6221000002", 11m) + "]}";
                PullApplier.Apply(pull, cache, true);
                Assert.Equal(11m, cache.ById("srv-tomato").Price);
            }
        }

        /// <summary>Import one row against the seeded catalogue.</summary>
        private static void ImportRow(RetailCatalogCache cache, string row)
        {
            var sink = new LocalCatalogImportSink(cache);
            var preview = CatalogImportRunner.Preview(Csv(row), sink.ReadAll(), null);
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.True(result.Applied);
        }

        /// <summary>Sell through the real commit path: outbox op, journal
        /// and the local stock decrement in one transaction, the catalogue
        /// file ATTACHed exactly as the till does it.</summary>
        private void Sell(string productId, string name, decimal qty, decimal unitPrice)
        {
            // Its own directory: PosLocalDb looks beside pos.db for legacy
            // outbox.db/sales.db to import, and the temp root is shared.
            var posDir = Path.Combine(Path.GetTempPath(),
                "import-survives-pos-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(posDir);
            var posPath = Path.Combine(posDir, "pos.db");
            try
            {
                var sale = new SaleBuilder();
                sale.AddLine(new SaleLine
                    { ProductId = productId, Name = name, Qty = qty, UnitPrice = unitPrice });
                sale.AddPayment("cash", sale.Total);
                sale.Close();
                using (var db = new PosLocalDb(posPath))
                {
                    var oversold = db.CommitSale(
                        OutboxPayloads.Sale(sale), sale, "shift-1", _path);
                    Assert.Empty(oversold);
                }
            }
            finally
            {
                Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
                try { Directory.Delete(posDir, true); } catch { }
            }
        }

        [Fact]
        public void A_Sale_After_An_Import_Stock_Edit_Survives_The_Pull()
        {
            // Code HOLD on #1850: the import recorded stock 40 in the
            // override and the pull re-applied it, but the sale decrement
            // moved only the row - so selling 3 left 37 locally and the
            // next pull silently put the 3 back, every pull.
            using (var cache = new RetailCatalogCache(_path))
            {
                SeedServerTea(cache);
                ImportRow(cache, "6221000001,شاي,Tea,بقالة,piece,12.50,,40,,,1");
                Assert.Equal(40m, cache.ById("srv-tea").Stock.Value);
            }

            Sell("srv-tea", "شاي", 3m, 12.5m);

            using (var cache = new RetailCatalogCache(_path))
            {
                Assert.Equal(37m, cache.ById("srv-tea").Stock.Value);

                // Restart sync: the server still holds the old tea.
                var pull = "{\"ok\":true,\"products\":[" +
                           ServerProduct("srv-tea", "Tea", "6221000001", 10m) + "]}";
                PullApplier.Apply(pull, cache, true);
                var tea = cache.ById("srv-tea");
                Assert.Equal(37m, tea.Stock.Value); // not back to the imported 40
                Assert.Equal(12.5m, tea.Price);

                // And it stays sold on the pull after that, not creeping back.
                PullApplier.Apply(pull, cache, true);
                Assert.Equal(37m, cache.ById("srv-tea").Stock.Value);
            }
        }

        [Fact]
        public void A_Price_Only_Import_Does_Not_Freeze_The_Stock_On_A_Sale()
        {
            // The sale moves the recorded stock only when the import
            // recorded one. A price-only import leaves the balance the
            // server's: gaining a stock record at the till would revert
            // every later restock to the post-sale number.
            using (var cache = new RetailCatalogCache(_path))
            {
                cache.Upsert(new RetailProduct
                {
                    Id = "srv-coffee", Name = "Coffee", NameAr = "قهوة", Price = 90m,
                    Stock = 5m, Barcode = "6221000003", Unit = "piece", Available = true,
                });
                ImportRow(cache, "6221000003,قهوة,Coffee,بقالة,piece,100,,,,,1");
                var coffee = cache.ById("srv-coffee");
                Assert.Equal(100m, coffee.Price);
                Assert.Equal(5m, coffee.Stock.Value);
                Assert.DoesNotContain("\"stock\"", coffee.ImportOverride);
            }

            Sell("srv-coffee", "قهوة", 2m, 100m);

            using (var cache = new RetailCatalogCache(_path))
            {
                Assert.Equal(3m, cache.ById("srv-coffee").Stock.Value);
                // The server restocked to 10 and still holds the old price:
                // the price edit is kept, the restock lands.
                var pull = "{\"ok\":true,\"products\":[" +
                           ServerProduct("srv-coffee", "Coffee", "6221000003", 90m, 10m) + "]}";
                PullApplier.Apply(pull, cache, true);
                var coffee = cache.ById("srv-coffee");
                Assert.Equal(100m, coffee.Price);
                Assert.Equal(10m, coffee.Stock.Value);
            }
        }

        [Fact]
        public void A_Sale_Still_Decrements_A_Catalogue_Without_The_Override_Column()
        {
            // A catalogue file from before the override column existed, sold
            // from before anything opened it since the upgrade: no column
            // means no override to move, and the sale must not fail on it.
            using (var db = new Microsoft.Data.Sqlite.SqliteConnection(
                       "Data Source=" + _path + ";Pooling=False"))
            {
                db.Open();
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText =
                        "CREATE TABLE products (id TEXT PRIMARY KEY, stock REAL);" +
                        "INSERT INTO products (id, stock) VALUES ('srv-tea', 40);";
                    cmd.ExecuteNonQuery();
                }
            }

            Sell("srv-tea", "شاي", 3m, 12.5m);

            using (var db = new Microsoft.Data.Sqlite.SqliteConnection(
                       "Data Source=" + _path + ";Pooling=False"))
            {
                db.Open();
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText = "SELECT stock FROM products WHERE id = 'srv-tea';";
                    Assert.Equal(37m, Convert.ToDecimal(cmd.ExecuteScalar()));
                }
            }
        }
    }
}
