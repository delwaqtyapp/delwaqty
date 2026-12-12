using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Import;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The door the shopkeeper sees: one catalogue, one preview, one apply. These tests are about
    /// the wiring rather than the rules - the rules have their own tests - because the defect this
    /// class prevents is two surfaces answering differently about the same file.
    /// </summary>
    public class CatalogImportDoorTests : IDisposable
    {
        private const string Header = "barcode,name_ar,price,unit,stock,image";

        private readonly List<string> _temp = new List<string>();

        public void Dispose()
        {
            foreach (var f in _temp) { try { File.Delete(f); } catch { } }
        }

        private string TempFile(string name, byte[] bytes)
        {
            var dir = Path.Combine(Path.GetTempPath(), "door-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            var path = Path.Combine(dir, name);
            File.WriteAllBytes(path, bytes);
            _temp.Add(path);
            return path;
        }

        private sealed class RecordingSink : ICatalogImportSink
        {
            public readonly List<ImportRow> Created = new List<ImportRow>();
            public readonly List<string> Updated = new List<string>();
            public bool SupportsPharmacyColumns { get; set; }
            public bool SupportsPictureFiles { get; set; }
            private readonly List<CatalogProductRecord> _shop;

            public RecordingSink(List<CatalogProductRecord> shop) { _shop = shop; }

            public IList<CatalogProductRecord> ReadAll() { return _shop; }
            public void Begin() { }
            public string Create(ImportRow row) { Created.Add(row); return "new-" + Created.Count; }
            public void Update(string productId, ImportRow row) { Updated.Add(productId); }
            public void Commit() { }
            public void Rollback() { }
        }

        [Fact]
        public void The_Door_Applies_Through_The_Catalogue_It_Previewed()
        {
            // The preview says one row is new. Before apply runs, the catalogue gains a product with
            // that barcode - another till, or the same shop on another device. Apply must see that,
            // which it only can if it is writing to the very catalogue the preview read.
            var shop = new List<CatalogProductRecord>();
            var sink = new RecordingSink(shop);
            var door = new CatalogImportDoor(sink);
            var text = Header + "\r\n6221031234567,طماطم,12.50,kg,40,\r\n";

            var preview = door.Preview(text, null);
            Assert.Equal(1, preview.NewCount);

            shop.Add(new CatalogProductRecord { Id = "p-1", Barcode = "6221031234567", NameAr = "طماطم", Price = 11m });

            var result = door.Apply(preview, false);

            Assert.Empty(sink.Created);
            Assert.Equal(0, result.Created);
            Assert.Equal(new[] { "p-1" }, sink.Updated);
            Assert.Equal(1, shop.Count);
        }

        [Fact]
        public void A_Pharmacy_File_Cannot_Reach_The_Till_Catalogue_Through_The_Door()
        {
            // The door the shop sees is built on the till's own catalogue, which cannot hold the five
            // pharmacy columns. The preview refuses, and apply - handed the same sink - writes nothing.
            var shop = new List<CatalogProductRecord>();
            var sink = new RecordingSink(shop);
            var door = new CatalogImportDoor(sink);
            var text = "barcode,name_ar,price,scientific_name,form,concentration,pack_size,prescription\r\n"
                + "6221031234599,بنادول 500,25.00,Paracetamol,أقراص,500mg,20,1\r\n";

            var preview = door.Preview(text, null);
            Assert.Equal(5, preview.PharmacyColumns.Count);
            Assert.Equal(0, preview.NewCount);

            var result = door.Apply(preview, false);

            Assert.Empty(sink.Created);
            Assert.Equal(0, result.Created);
            Assert.Empty(shop);
        }

        [Fact]
        public void A_Rejected_Row_Stops_The_Whole_File_Until_The_Shop_Accepts_The_Rest()
        {
            // The shop sees one bad row and four hundred good ones. Nothing is written until it says
            // so, and then the result names the line it left out - the merchant's decision, made on
            // the preview, not a silent drop.
            var shop = new List<CatalogProductRecord>();
            var sink = new RecordingSink(shop);
            var door = new CatalogImportDoor(sink);
            var text = Header + "\r\n"
                + "6221031234567,طماطم,12.50,kg,40,\r\n"
                + "6221031234568,,9.00,kg,60,\r\n";
            var preview = door.Preview(text, null);
            Assert.Equal(1, preview.NewCount);
            Assert.Equal(1, preview.RejectedCount);

            var refused = door.Apply(preview, false);
            Assert.False(refused.Applied);
            Assert.Empty(sink.Created);

            var partial = door.Apply(preview, true);
            Assert.True(partial.Applied);
            Assert.Equal(1, partial.Created);
            Assert.Equal(1, partial.Skipped);
            Assert.Contains(partial.SkippedReasons, r => r.Contains("3"));
        }

        [Fact]
        public void A_File_Saved_By_Excel_With_A_Byte_Order_Mark_Reads_With_Its_Arabic_Names_Intact()
        {
            var body = Header + "\r\n6221031234567,طماطم بلدي,12.50,kg,40,\r\n";
            var bytes = new List<byte> { 0xEF, 0xBB, 0xBF };
            bytes.AddRange(Encoding.UTF8.GetBytes(body));
            var path = TempFile("products.csv", bytes.ToArray());

            var text = CatalogImportDoor.Read(path);
            var shop = new List<CatalogProductRecord>();
            var door = new CatalogImportDoor(new RecordingSink(shop));
            var preview = door.Preview(text, null);

            Assert.Equal(1, preview.NewCount);
            Assert.Equal("طماطم بلدي", preview.Rows[0].NameAr);
        }

        [Fact]
        public void A_File_That_Is_Not_Utf8_Is_Refused_In_Words_Rather_Than_Shown_As_Nonsense()
        {
            // Excel's plain "CSV" saves Arabic as Windows-1256. Reading that as UTF-8 would show the
            // shop a preview of gibberish and then write gibberish; the door says what to do instead.
            var body = Header + "\r\n6221031234567,طماطم,12.50,kg,40,\r\n";
            // A byte that cannot appear in UTF-8 at all: what a Windows-1256 save looks like to a
            // UTF-8 reader.
            var bytes = Encoding.UTF8.GetBytes(body);
            bytes[bytes.Length - 3] = 0xFF;
            var path = TempFile("products.csv", bytes);

            var ex = Assert.Throws<ImportFileUnreadable>(() => CatalogImportDoor.Read(path));
            Assert.Contains("UTF-8", ex.Message);
        }

        [Fact]
        public void The_Pictures_In_The_Folder_Are_The_Ones_The_Preview_Is_Given()
        {
            var dir = Path.Combine(Path.GetTempPath(), "pics-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            File.WriteAllBytes(Path.Combine(dir, "tomato.jpg"), new byte[] { 1, 2, 3 });
            File.WriteAllBytes(Path.Combine(dir, "potato.PNG"), new byte[] { 1, 2, 3 });
            File.WriteAllText(Path.Combine(dir, "notes.txt"), "not a picture");
            try
            {
                var names = CatalogImportDoor.PicturesIn(dir);

                Assert.Equal(2, names.Count);
                Assert.Contains("tomato.jpg", names);
                Assert.Contains("potato.PNG", names);
                Assert.DoesNotContain("notes.txt", names);
            }
            finally { Directory.Delete(dir, true); }
        }

        [Fact]
        public void A_Picture_From_The_Folder_Lands_As_A_Warning_Naming_The_File()
        {
            var dir = Path.Combine(Path.GetTempPath(), "pics-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            File.WriteAllBytes(Path.Combine(dir, "tomato.jpg"), new byte[] { 1, 2, 3 });
            try
            {
                var door = new CatalogImportDoor(new RecordingSink(new List<CatalogProductRecord>()));
                var text = Header + "\r\n6221031234567,طماطم,12.50,kg,40,tomato.jpg\r\n";

                var preview = door.Preview(text, new ImportOptions { ImageFiles = CatalogImportDoor.PicturesIn(dir) });

                Assert.Equal(1, preview.NewCount);
                Assert.Equal(1, preview.WarningCount);
                Assert.Contains("tomato.jpg", preview.WarningRows[0].Warning);
            }
            finally { Directory.Delete(dir, true); }
        }

        [Fact]
        public void A_Locked_Licence_Previews_But_Apply_Writes_Nothing()
        {
            var sink = new RecordingSink(new List<CatalogProductRecord>());
            var door = new CatalogImportDoor(sink, () => false);
            var text = Header + "\r\n6221031234567,طماطم,12.50,kg,40,\r\n";

            var preview = door.Preview(text, null); // read: allowed while locked
            Assert.Equal(1, preview.NewCount);

            var result = door.Apply(preview, false);
            Assert.False(result.Applied);
            Assert.Empty(sink.Created);
            Assert.Empty(sink.Updated);
            Assert.Contains(result.SkippedReasons, r => r.StartsWith("LICENSE_LOCKED"));
        }

        [Fact]
        public void A_Licence_Lapsing_Between_Preview_And_Apply_Still_Stops_The_Write()
        {
            var allowed = true;
            var sink = new RecordingSink(new List<CatalogProductRecord>());
            var door = new CatalogImportDoor(sink, () => allowed);
            var text = Header + "\r\n6221031234567,طماطم,12.50,kg,40,\r\n";
            var preview = door.Preview(text, null);

            allowed = false; // lapsed while the shop read the preview
            var refused = door.Apply(preview, false);
            Assert.False(refused.Applied);
            Assert.Empty(sink.Created);

            allowed = true; // renewed: the same preview now applies
            var applied = door.Apply(preview, false);
            Assert.True(applied.Applied);
            Assert.Single(sink.Created);
        }
    }
}
