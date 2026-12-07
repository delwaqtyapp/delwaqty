using System;
using System.IO;
using System.Linq;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Catalog.Import;
using Microsoft.Data.Sqlite;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// Applying a previewed file to the shop's own catalogue: what lands, what is kept when the
    /// file was blank, and the picture rule that refuses a row rather than importing a product
    /// with no picture.
    /// </summary>
    public sealed class CatalogImportApplierTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "catimport-" + Guid.NewGuid().ToString("N"));
        private readonly string _images;
        private readonly string _shopImages;
        private readonly string _dbPath;

        public CatalogImportApplierTests()
        {
            Directory.CreateDirectory(_dir);
            _images = Path.Combine(_dir, "images");
            _shopImages = Path.Combine(_dir, "shop-images");
            _dbPath = Path.Combine(_dir, "products.db");
            Directory.CreateDirectory(_images);
        }

        public void Dispose()
        {
            try { if (Directory.Exists(_dir)) Directory.Delete(_dir, true); } catch { }
        }

        private static CatalogImportPlan Plan(string csv, CatalogImportContext context)
        {
            return CatalogImportValidator.Validate(CatalogImportParser.ParseText(csv), context);
        }

        private CatalogImportContext ShopFrom(RetailCatalogCache cache)
        {
            var context = new CatalogImportContext();
            context.Existing.AddRange(cache.All());
            return context;
        }

        private CatalogImportApplyOptions Options()
        {
            return new CatalogImportApplyOptions { ImageFolder = _images, ImageDestination = _shopImages };
        }

        [Fact]
        public void A_new_row_lands_in_the_catalogue_with_what_the_file_said()
        {
            using (var cache = new RetailCatalogCache(_dbPath))
            {
                var plan = Plan(
                    "barcode,name_ar,name_en,category,unit,price,compare_at_price,stock,sku,available\r\n" +
                    "6221,سكر,Sugar,بقالة,kg,26.00,32.00,12.5,SKU-1,0\r\n",
                    new CatalogImportContext());

                var result = CatalogImportApplier.Apply(plan, cache, Options());

                Assert.Null(result.Error);
                Assert.Equal(1, result.Created);
                Assert.Equal(0, result.Updated);
                Assert.Empty(result.Rejected);
                Assert.Equal(1, cache.Count());
            }

            using (var cache = new RetailCatalogCache(_dbPath))
            {
                var product = cache.All()[0];
                Assert.StartsWith("local-", product.Id);
                Assert.Equal("سكر", product.NameAr);
                Assert.Equal("Sugar", product.Name);
                Assert.Equal("بقالة", product.Category);
                Assert.Equal("kg", product.Unit);
                Assert.Equal(26.00m, product.Price);
                Assert.Equal(32.00m, product.CompareAtPrice.Value);
                Assert.Equal(12.5m, product.Stock.Value);
                Assert.Equal("SKU-1", product.Sku);
                Assert.False(product.Available);
                Assert.Equal("6221", product.Barcode);
                Assert.False(string.IsNullOrEmpty(product.SearchNorm));
                Assert.False(string.IsNullOrEmpty(product.UpdatedAt));
            }
        }

        [Fact]
        public void An_update_keeps_everything_the_file_left_blank()
        {
            using (var cache = new RetailCatalogCache(_dbPath))
            {
                cache.Upsert(new RetailProduct
                {
                    Id = "p1", NameAr = "سكر", Name = "Sugar", Barcode = "6221", Price = 26m,
                    Stock = 40m, Unit = "kg", Category = "بقالة", Image = "sugar.jpg",
                    CompareAtPrice = 32m, Sku = "SKU-1", Available = true,
                });

                // The file says one thing only: the price went up.
                var plan = Plan("barcode,name_ar,price\r\n6221,سكر,28.00\r\n", ShopFrom(cache));
                Assert.Equal(CatalogImportState.Update, plan.Rows[0].State);

                var result = CatalogImportApplier.Apply(plan, cache, Options());
                Assert.Equal(1, result.Updated);
                Assert.Equal(0, result.Created);
            }

            using (var cache = new RetailCatalogCache(_dbPath))
            {
                var product = cache.ById("p1");
                Assert.Equal(28.00m, product.Price);
                Assert.Equal("سكر", product.NameAr);
                Assert.Equal("Sugar", product.Name);
                Assert.Equal(40m, product.Stock.Value);
                Assert.Equal("kg", product.Unit);
                Assert.Equal("بقالة", product.Category);
                Assert.Equal("sugar.jpg", product.Image);
                Assert.Equal(32m, product.CompareAtPrice.Value);
                Assert.Equal("SKU-1", product.Sku);
                Assert.True(product.Available);
            }
        }

        [Fact]
        public void A_picture_named_but_not_on_disk_rejects_that_row_and_writes_nothing()
        {
            using (var cache = new RetailCatalogCache(_dbPath))
            {
                // The validator was told the folder holds the picture; at apply time it does
                // not, and that is the case this rule exists for.
                var context = new CatalogImportContext();
                context.ImageFileNames.Add("tomato.jpg");
                var plan = Plan("barcode,name_ar,price,image\r\n6221,طماطم,12.50,tomato.jpg\r\n", context);
                Assert.Equal(CatalogImportState.New, plan.Rows[0].State);

                var result = CatalogImportApplier.Apply(plan, cache, Options());

                Assert.Equal(0, result.Created);
                Assert.Equal(1, result.Rejected.Count);
                Assert.Equal("tomato.jpg", result.Rejected[0].File);
                Assert.Contains("tomato.jpg", result.Rejected[0].ReasonText);
                Assert.Equal(0, cache.Count());
                // The plan is not rewritten: adding the picture and pressing apply again has
                // to work, so the row still says what the validator said.
                Assert.Equal(CatalogImportState.New, plan.Rows[0].State);
            }
        }

        [Fact]
        public void A_picture_on_disk_is_copied_once_and_each_row_keeps_its_name()
        {
            File.WriteAllBytes(Path.Combine(_images, "tomato.jpg"), new byte[] { 1, 2, 3 });
            using (var cache = new RetailCatalogCache(_dbPath))
            {
                var context = new CatalogImportContext();
                context.ImageFileNames.Add("tomato.jpg");
                context.ImageFileNames.Add("TOMATO.JPG");
                var plan = Plan(
                    "barcode,name_ar,price,image\r\n" +
                    "6221,طماطم,12.50,tomato.jpg\r\n" +
                    "6222,طماطم بلدي,13.50,TOMATO.JPG\r\n",
                    context);

                var result = CatalogImportApplier.Apply(plan, cache, Options());

                Assert.Equal(2, result.Created);
                Assert.Empty(result.Rejected);
                Assert.Equal(2, cache.Count());
                Assert.Equal(1, Directory.GetFiles(_shopImages).Length);
                Assert.Equal("tomato.jpg", cache.All()[0].Image);
                Assert.Equal("TOMATO.JPG", cache.All()[1].Image);
            }
        }

        [Fact]
        public void Reimporting_the_fixed_file_updates_instead_of_duplicating()
        {
            // The contract's second rule, end to end: the shop fixes a file and imports it
            // again, and the second import updates what the first one created.
            const string csv = "barcode,name_ar,price\r\n6221,سكر,26.00\r\n6222,شاي,40.00\r\n";
            using (var cache = new RetailCatalogCache(_dbPath))
            {
                var first = CatalogImportApplier.Apply(Plan(csv, new CatalogImportContext()), cache, Options());
                Assert.Equal(2, first.Created);

                var second = CatalogImportApplier.Apply(Plan(csv, ShopFrom(cache)), cache, Options());
                Assert.Equal(0, second.Created);
                Assert.Equal(2, second.Updated);
                Assert.Equal(2, cache.Count());
            }
        }

        [Fact]
        public void An_old_catalogue_gains_the_new_columns_and_keeps_its_rows()
        {
            // The upgrade path that matters: a shop's products.db was created before any of
            // these columns existed. Opening it must add them, not recreate the table.
            using (var db = new SqliteConnection(
                new SqliteConnectionStringBuilder { DataSource = _dbPath, Pooling = false }.ToString()))
            {
                db.Open();
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText =
                        "CREATE TABLE products (id TEXT PRIMARY KEY, name TEXT, name_ar TEXT," +
                        " price REAL NOT NULL DEFAULT 0, stock REAL, barcode TEXT, search_norm TEXT," +
                        " updated_at TEXT, unit TEXT);" +
                        "INSERT INTO products (id, name_ar, price, unit) VALUES ('old-1', 'أرز', 28, 'kg');";
                    cmd.ExecuteNonQuery();
                }
            }

            using (var cache = new RetailCatalogCache(_dbPath))
            {
                var old = cache.ById("old-1");
                Assert.NotNull(old);
                Assert.Equal(28m, old.Price);
                Assert.Equal("kg", old.Unit);
                Assert.Null(old.Category);
                Assert.True(old.Available);

                var plan = Plan("barcode,name_ar,price,category\r\n6221,سكر,26,بقالة\r\n", ShopFrom(cache));
                var result = CatalogImportApplier.Apply(plan, cache, Options());
                Assert.Equal(1, result.Created);
                Assert.Equal(2, cache.Count());
                Assert.Equal("بقالة", cache.All().First(p => p.Barcode == "6221").Category);
                Assert.Equal(28m, cache.ById("old-1").Price);
            }
        }
    }
}
