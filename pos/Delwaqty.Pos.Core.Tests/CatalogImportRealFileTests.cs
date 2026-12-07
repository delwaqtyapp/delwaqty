using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Catalog.Import;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// One real file, imported the way a merchant's file arrives: a checked-in CSV rather than
    /// rows built in code, because the thing under test is whether the parser survives what a
    /// spreadsheet actually produces. The fixture carries a UTF-8 BOM, a header cell with a
    /// trailing space, a column the contract does not define, a quoted name containing a comma,
    /// a trailing row of empty cells, and four rows that must be refused with reasons a merchant
    /// can act on: a duplicate barcode, a price that is not a number, a price with the currency
    /// written in it, and a picture that is not in the folder.
    ///
    /// Then it is applied to a real catalogue and read back row by row, which is the applier's
    /// half of the merchant's path. The receipt half needs the WPF app on Windows.
    /// </summary>
    public sealed class CatalogImportRealFileTests : IDisposable
    {
        private const string Fixture = "catalog-400.csv";
        private const string MissingPicture = "missing.jpg";

        private readonly string _dir = Path.Combine(Path.GetTempPath(), "catreal-" + Guid.NewGuid().ToString("N"));
        private readonly string _images;
        private readonly string _shopImages;
        private readonly string _dbPath;

        public CatalogImportRealFileTests()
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

        private static string FixturePath()
        {
            var dir = new DirectoryInfo(Directory.GetCurrentDirectory());
            for (var i = 0; i < 10 && dir != null; i++)
            {
                var candidate = Path.Combine(dir.FullName, "pos", "Delwaqty.Pos.Core.Tests", "TestData", Fixture);
                if (File.Exists(candidate)) return candidate;
                dir = dir.Parent;
            }
            return null;
        }

        [Fact]
        public void The_file_reads_with_its_awkward_header_and_its_four_bad_rows_named()
        {
            var path = FixturePath();
            Assert.True(path != null, "no TestData/" + Fixture + " above " + Directory.GetCurrentDirectory());

            // Parsed from BYTES, so the BOM Excel writes is really there.
            var file = CatalogImportParser.Parse(File.ReadAllBytes(path));
            Assert.Null(file.FileError);

            // "price " with a trailing space is the price column, and supplier_cost is a column
            // the contract does not define: reported, never a rejection.
            Assert.True(file.HasColumn("price"));
            Assert.Equal(new[] { "supplier_cost" }, file.IgnoredColumns.ToArray());

            var context = new CatalogImportContext();
            foreach (var image in PictureNames(file))
            {
                if (image != MissingPicture) context.ImageFileNames.Add(image);
            }

            var plan = CatalogImportValidator.Validate(file, context);

            // 400 rows, not 401: the trailing row of empty cells is a blank line, not a row.
            Assert.Null(plan.FileError);
            Assert.Equal(400, plan.Rows.Count);
            Assert.Equal(2, plan.Rows[0].Line);

            Assert.Equal(396, plan.NewCount);
            Assert.Equal(0, plan.UpdateCount);
            Assert.Equal(4, plan.RejectedCount);
            Assert.Equal(new[] { 398, 399, 400, 401 },
                plan.RejectedRows.Select(r => r.Line).ToArray());
            Assert.Equal(CatalogImportReason.DuplicateBarcodeInFile, plan.RejectedRows[0].Reason);
            Assert.Equal(CatalogImportReason.PriceNotANumber, plan.RejectedRows[1].Reason);
            Assert.Contains("abc", plan.RejectedRows[1].ReasonText);
            Assert.Equal(CatalogImportReason.PriceNotANumber, plan.RejectedRows[2].Reason);
            Assert.Contains("ج.م", plan.RejectedRows[2].ReasonText);
            Assert.Equal(CatalogImportReason.ImageNotFound, plan.RejectedRows[3].Reason);
            Assert.Contains(MissingPicture, plan.RejectedRows[3].ReasonText);
        }

        [Fact]
        public void The_awkward_rows_read_exactly_as_a_shopkeeper_wrote_them()
        {
            var plan = ReadPlan();
            var rows = plan.Rows;

            var beef = rows[0];
            Assert.Equal("لحم بقري بلدي ١ كجم", beef.NameAr);
            Assert.Equal("kg", beef.Unit);
            Assert.Equal(340.00m, beef.Price.Value);
            Assert.Equal(12.5m, beef.Stock.Value);
            Assert.Equal("لحوم", beef.Category);

            var oil = rows[1];
            Assert.Equal("litre", oil.Unit);
            Assert.Equal(1.5m, oil.Stock.Value);

            var water = rows[2];
            Assert.Equal("ml", water.Unit);
            Assert.Equal(500m, water.Stock.Value);

            // A comma inside the Arabic name: the quoting held, and the row is not shifted.
            var quoted = rows[3];
            Assert.Equal("زيت عافية, ١ لتر", quoted.NameAr);
            Assert.Equal(64.00m, quoted.Price.Value);
            Assert.Equal(CatalogImportState.New, quoted.State);

            // Loose goods with no barcode at all are a product, not an error.
            var loose = rows[4];
            Assert.Null(loose.Barcode);
            Assert.Null(loose.Unit);
            Assert.Null(loose.Stock);
            Assert.Equal(CatalogImportState.New, loose.State);

            var stopped = rows[5];
            Assert.True(stopped.AvailableGiven);
            Assert.False(stopped.Available);

            var compared = rows[6];
            Assert.Equal(180.00m, compared.CompareAtPrice.Value);
            Assert.Equal(24m, compared.Stock.Value);
        }

        [Fact]
        public void The_whole_catalogue_lands_in_a_real_local_database_and_reads_back()
        {
            CatalogImportContext context;
            var plan = ReadPlan(out context);

            // The merchant's folder holds the pictures the file names, except the one it does not.
            foreach (var image in context.ImageFileNames)
            {
                File.WriteAllBytes(Path.Combine(_images, image), new byte[] { 1, 2, 3 });
            }

            using (var cache = new RetailCatalogCache(_dbPath))
            {
                var result = CatalogImportApplier.Apply(plan, cache,
                    new CatalogImportApplyOptions { ImageFolder = _images, ImageDestination = _shopImages });

                Assert.Null(result.Error);
                Assert.Equal(396, result.Created);
                Assert.Equal(0, result.Updated);
                Assert.Empty(result.Rejected);
                Assert.Equal(4, result.AlreadyRejected);
                Assert.Equal(396, cache.Count());
            }

            using (var cache = new RetailCatalogCache(_dbPath))
            {
                var all = cache.All();
                Assert.Equal(396, all.Count);

                // Every row that landed is a sellable row: a price, a search key, a name.
                Assert.All(all, p => Assert.True(p.Price > 0m, "no price on " + p.NameAr));
                Assert.All(all, p => Assert.False(string.IsNullOrEmpty(p.SearchNorm), "no search key on " + p.NameAr));
                Assert.All(all, p => Assert.False(string.IsNullOrEmpty(p.NameAr), "no name on " + p.Id));

                // Units survived the round trip, one for one.
                Assert.Equal(plan.NewRows.Count(r => r.Unit != null), all.Count(p => p.Unit != null));

                var beef = all.First(p => p.Barcode == "6221031900001");
                Assert.Equal("لحم بقري بلدي ١ كجم", beef.NameAr);
                Assert.Equal(340.00m, beef.Price);
                Assert.Equal(12.5m, beef.Stock.Value);
                Assert.Equal("kg", beef.Unit);
                Assert.Equal("لحوم", beef.Category);
                Assert.Equal("beef.jpg", beef.Image);

                // The duplicate row did not become a second product.
                Assert.Equal(1, all.Count(p => p.Barcode == "6221031900001"));
                // A rejected row left nothing behind.
                Assert.DoesNotContain(all, p => p.NameAr == "سكر ناعم");
                Assert.DoesNotContain(all, p => p.NameAr == "قهوة تركي");

                // The loose product is findable by the name the shopkeeper typed.
                var hits = cache.Search("بقدونس", 10);
                Assert.Contains(hits, h => h.Product.NameAr == "بقدونس بلدي طازج");
            }
        }

        private CatalogImportPlan ReadPlan()
        {
            CatalogImportContext ignored;
            return ReadPlan(out ignored);
        }

        private CatalogImportPlan ReadPlan(out CatalogImportContext context)
        {
            var path = FixturePath();
            Assert.True(path != null, "no TestData/" + Fixture + " above " + Directory.GetCurrentDirectory());
            var file = CatalogImportParser.Parse(File.ReadAllBytes(path));
            context = new CatalogImportContext();
            foreach (var image in PictureNames(file))
            {
                if (image != MissingPicture) context.ImageFileNames.Add(image);
            }
            return CatalogImportValidator.Validate(file, context);
        }

        private static List<string> PictureNames(CatalogImportFile file)
        {
            var names = new List<string>();
            foreach (var record in file.Records)
            {
                var image = CatalogImportText.Trim(file.Cell(record, "image"));
                if (image != null && !names.Contains(image)) names.Add(image);
            }
            return names;
        }
    }
}
