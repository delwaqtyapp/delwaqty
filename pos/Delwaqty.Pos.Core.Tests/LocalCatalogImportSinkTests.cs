using System;
using System.IO;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Import;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The import writing the till's own catalogue: the contract's first real sink, and the one
    /// that has to hold the whole file or none of it.
    /// </summary>
    public class LocalCatalogImportSinkTests : IDisposable
    {
        private const string Header =
            "barcode,name_ar,name_en,category,unit,price,compare_at_price,stock,image,sku,available";

        private readonly string _path;

        public LocalCatalogImportSinkTests()
        {
            _path = Path.Combine(Path.GetTempPath(), "catalog-import-" + Guid.NewGuid().ToString("N") + ".db");
        }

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

        [Fact]
        public void A_Real_Catalogue_That_Fails_Mid_Apply_Is_Left_As_It_Was()
        {
            // Not a fake sink: the real cache, real transaction, and a write that fails on the
            // second row. A file that half-lands is a catalogue the shop cannot trust, so the
            // question is what the catalogue holds afterwards, not what the result says.
            var text = Csv(
                "6221031234567,طماطم,Tomato,خضروات,kg,12.50,,40,,,1",
                "6221031234568,بطاطس,Potato,خضروات,kg,9.00,,60,,,1",
                "6221031234569,بصل,Onion,خضروات,kg,7.00,,30,,,1");
            using (var cache = new RetailCatalogCache(_path))
            {
                var ids = 0;
                Func<string> newId = () =>
                {
                    if (++ids == 2) throw new IOException("disk full");
                    return "id-" + ids;
                };
                var sink = new LocalCatalogImportSink(cache, newId);

                var preview = CatalogImportRunner.PreviewWithSink(text, sink, null);
                Assert.Equal(3, preview.NewCount);
                Assert.Throws<IOException>(() => CatalogImportRunner.Apply(preview, sink, false));

                Assert.Equal(0, cache.Count());
            }
        }

        [Fact]
        public void An_Import_Writes_The_Catalogue_And_A_Second_Run_Changes_Nothing()
        {
            var text = Csv(
                "6221031234567,طماطم,Tomato,خضروات,kg,12.50,,40,,,1",
                "6221031234568,بطاطس,Potato,خضروات,kg,9.00,,60,,,1");
            using (var cache = new RetailCatalogCache(_path))
            {
                var sink = new LocalCatalogImportSink(cache);

                var first = CatalogImportRunner.Preview(text, sink.ReadAll(), null);
                var result = CatalogImportRunner.Apply(first, sink, false);
                Assert.True(result.Applied);
                Assert.Equal(2, result.Created);
                Assert.Equal(2, cache.Count());

                var tomato = cache.All().Find(p => p.Barcode == "6221031234567");
                Assert.NotNull(tomato);
                Assert.Equal("kg", tomato.Unit);
                Assert.Equal(12.5m, tomato.Price);
                Assert.Equal(40m, tomato.Stock.Value);
                Assert.Equal("خضروات", tomato.Category);

                // the second run finds the products it created and changes nothing
                var again = CatalogImportRunner.Preview(text, sink.ReadAll(), null);
                var second = CatalogImportRunner.Apply(again, sink, false);
                Assert.Equal(0, second.Created);
                Assert.Equal(2, second.Unchanged);
                Assert.Equal(2, cache.Count());
            }
        }

        [Fact]
        public void A_Run_That_Fails_Before_Commit_Leaves_The_Catalogue_As_It_Was()
        {
            var text = Csv("6221031234567,طماطم,Tomato,خضروات,kg,12.50,,40,,,1");
            using (var cache = new RetailCatalogCache(_path))
            {
                var sink = new LocalCatalogImportSink(cache);
                var preview = CatalogImportRunner.Preview(text, sink.ReadAll(), null);
                Assert.Equal(1, preview.NewCount);

                sink.Begin();
                sink.Create(preview.Rows[0]);
                Assert.Equal(1, cache.Count());   // written, and visible inside the transaction
                sink.Rollback();

                Assert.Equal(0, cache.Count());
            }
        }

        [Fact]
        public void A_Picture_From_The_Shops_Folder_Is_Copied_And_The_Stored_Path_Points_At_The_Copy()
        {
            // A bare "tomato.jpg" is a filename with no home: the folder the shop picked can be a USB
            // stick that is not there tomorrow. What lands in the catalogue has to be a path to a file
            // that exists on this device, so the assertion is the file, not the string.
            var pictures = Path.Combine(Path.GetTempPath(), "pics-" + Guid.NewGuid().ToString("N"));
            var store = Path.Combine(Path.GetTempPath(), "store-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(pictures);
            File.WriteAllBytes(Path.Combine(pictures, "tomato.jpg"), new byte[] { 0xFF, 0xD8, 0xFF, 0xD9 });
            try
            {
                var text = Csv("6221031234588,طماطم,,خضروات,kg,12.50,,40,tomato.jpg,,1");
                using (var cache = new RetailCatalogCache(_path))
                {
                    var sink = new LocalCatalogImportSink(cache, null, store);
                    sink.PicturesFolder = pictures;
                    var preview = CatalogImportRunner.PreviewWithSink(text, sink,
                        new ImportOptions { ImageFiles = new[] { "tomato.jpg" } });
                    Assert.Equal(1, preview.NewCount);
                    Assert.Equal(0, preview.NewWithNoPicture);

                    var result = CatalogImportRunner.Apply(preview, sink, false);
                    Assert.Equal(1, result.Created);

                    var product = cache.All()[0];
                    Assert.NotNull(product.ImageUrl);
                    Assert.True(File.Exists(product.ImageUrl), "the stored path is not a file that exists: " + product.ImageUrl);
                    Assert.Equal(store, Path.GetDirectoryName(product.ImageUrl));
                    Assert.Equal("tomato.jpg", Path.GetFileName(product.ImageUrl));
                }
            }
            finally
            {
                try { Directory.Delete(pictures, true); } catch { }
                try { Directory.Delete(store, true); } catch { }
            }
        }

        [Fact]
        public void A_File_Picture_With_No_Folder_Throws_Rather_Than_Storing_A_Bare_Name()
        {
            // The row says its picture is a file and the sink has no folder to read it from. Writing
            // the name anyway would put a path that points nowhere in the catalogue and report success.
            using (var cache = new RetailCatalogCache(_path))
            {
                var sink = new LocalCatalogImportSink(cache, null, Path.Combine(Path.GetTempPath(), "store-" + Guid.NewGuid().ToString("N")));
                var row = new ImportRow
                {
                    Line = 1, NameAr = "طماطم", Price = 12.5m, Stock = 40m, ImageRef = "tomato.jpg", ImageSource = "file",
                };
                sink.Begin();
                Assert.Throws<InvalidOperationException>(() => sink.Create(row));
                sink.Rollback();
                Assert.Equal(0, cache.Count());
            }
        }

        [Fact]
        public void A_New_Product_With_A_Blank_Stock_Cell_Keeps_Stock_Untracked()
        {
            var text = Csv("6221031234577,شاي العروسة,,بقالة,piece,20.00,,,,,1");
            using (var cache = new RetailCatalogCache(_path))
            {
                var sink = new LocalCatalogImportSink(cache);
                var preview = CatalogImportRunner.Preview(text, sink.ReadAll(), null);
                Assert.Equal(1, preview.NewWithoutStock);

                CatalogImportRunner.Apply(preview, sink, false);
                var product = cache.All()[0];
                Assert.Null(product.Stock);
            }
        }

        [Fact]
        public void The_Id_A_Created_Product_Gets_Is_The_Id_The_Import_Reports()
        {
            var text = Csv("6221031234567,طماطم,Tomato,خضروات,kg,12.50,,40,,,1");
            using (var cache = new RetailCatalogCache(_path))
            {
                var sink = new LocalCatalogImportSink(cache, () => "local-1");
                var preview = CatalogImportRunner.Preview(text, sink.ReadAll(), null);
                var result = CatalogImportRunner.Apply(preview, sink, false);

                Assert.Equal("local-1", result.Outcomes[0].ProductId);
                Assert.NotNull(cache.ById("local-1"));
            }
        }

        [Fact]
        public void A_Created_Product_Carries_A_Local_Id_So_It_Publishes_And_Survives_A_Full_Pull()
        {
            // The platform link: the publish sweep and the full pull both recognise a product
            // the server has never seen by its "local-" id alone. A plain guid would never be
            // published to the shop (so the customer app never sees the import) and the first
            // full pull would delete it from the till as a server product that went missing.
            var text = Csv("6221031234567,طماطم,Tomato,خضروات,kg,12.50,,40,,,1");
            using (var cache = new RetailCatalogCache(_path))
            {
                var sink = new LocalCatalogImportSink(cache);
                var preview = CatalogImportRunner.Preview(text, sink.ReadAll(), null);
                var result = CatalogImportRunner.Apply(preview, sink, false);

                var id = result.Outcomes[0].ProductId;
                Assert.StartsWith("local-", id);
                Assert.NotNull(cache.ById(id));
            }
        }
    }
}
