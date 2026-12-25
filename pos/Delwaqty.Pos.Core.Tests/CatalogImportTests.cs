using System;
using System.Collections.Generic;
using System.Text;
using Delwaqty.Pos.Core.Import;
using Delwaqty.Pos.Core.Licensing;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class CatalogImportTests
    {
        private const string Header =
            "item_id,barcode,name_ar,name_en,category,unit,price,compare_at_price,stock,image,image_url,sku,available";

        private static string File(params string[] rows)
        {
            var sb = new StringBuilder();
            sb.Append(Header).Append("\r\n");
            foreach (var r in rows) sb.Append(r).Append("\r\n");
            return sb.ToString();
        }

        private static CatalogProductRecord Product(string id, string nameAr, decimal price,
            string barcode = null, string sku = null, string unit = null, decimal? stock = null,
            string category = null, string imageUrl = null, bool available = true, string nameEn = null)
        {
            return new CatalogProductRecord
            {
                Id = id, NameAr = nameAr, Name = nameEn, Price = price, Barcode = barcode,
                Sku = sku, Unit = unit, Stock = stock, Category = category, ImageUrl = imageUrl,
                Available = available,
            };
        }

        private static ImportPreview PreviewOf(string csv)
        {
            return CatalogImportRunner.Preview(csv, new List<CatalogProductRecord>(), new ImportOptions());
        }

        [Fact]
        public void Preview_Names_An_Unknown_Column_That_Holds_Values()
        {
            // The typo'd header is the whole reason this exists: the shop's data for that column
            // is not imported, and a preview that says nothing reports a clean import over a loss.
            var preview = PreviewOf("name_ar,price,dosage_unit\r\nأرز,10,قرص\r\n");
            Assert.Equal(new[] { "dosage_unit" }, preview.UnknownColumns);
            Assert.True(preview.HasUnimportedColumns);
            Assert.Equal(1, preview.NewCount);   // named, not refused: the rest of the file still lands
            Assert.Equal(0, preview.RejectedCount);
        }

        [Fact]
        public void Preview_Leaves_An_Empty_Unknown_Column_Quiet()
        {
            // A spare column nobody filled is not something the shop has to fix.
            var preview = PreviewOf("name_ar,price,dosage_unit\r\nأرز,10,\r\n");
            Assert.Empty(preview.UnknownColumns);
            Assert.False(preview.HasUnimportedColumns);
        }

        [Fact]
        public void Preview_Names_An_Unnamed_Column_That_Holds_Values()
        {
            var preview = PreviewOf("name_ar,price,\r\nأرز,10,قرص\r\n");
            Assert.Equal(new[] { "(بدون اسم)" }, preview.UnknownColumns);
        }

        [Fact]
        public void Preview_Names_A_Repeated_Column_Whose_Later_Copy_Holds_Values()
        {
            // Only the first copy is read, so the second copy's values are not imported. Case does
            // not make two headers different columns; the name is reported as it was written.
            var preview = PreviewOf("name_ar,price,Price\r\nأرز,10,12\r\n");
            Assert.Equal(new[] { "Price" }, preview.DuplicateColumns);
            Assert.Empty(preview.UnknownColumns);
            Assert.True(preview.HasUnimportedColumns);
            Assert.Equal(10m, preview.Rows[0].Price);   // the first copy wins, as it always did
        }

        [Fact]
        public void Preview_Leaves_A_Repeated_Column_With_An_Empty_Later_Copy_Quiet()
        {
            var preview = PreviewOf("name_ar,price,price\r\nأرز,10,\r\n");
            Assert.Empty(preview.DuplicateColumns);
            Assert.False(preview.HasUnimportedColumns);
        }

        [Fact]
        public void Preview_Does_Not_Report_A_Picture_Update_On_A_Re_Import_Of_The_Same_File()
        {
            // The till keeps a folder picture as a copy, so the catalogue holds a path while the
            // row holds the name the shop typed. Re-importing the same sheet must come back
            // unchanged: a preview that says "update" on every row of a no-op teaches the shop to
            // ignore it, and the next real update goes unread.
            var shop = new List<CatalogProductRecord>
            {
                Product("p-1", "أرز", 10m, imageUrl: "/home/shop/pictures/bag.jpg"),
            };
            var csv = "name_ar,price,image\r\nأرز,10,bag.jpg\r\n";
            var options = new ImportOptions { ImageFiles = new List<string> { "bag.jpg" } };
            var preview = CatalogImportRunner.Preview(csv, shop, options);
            Assert.Equal(ImportRowState.Unchanged, preview.Rows[0].State);
            Assert.Empty(preview.Rows[0].Changes);
        }

        [Fact]
        public void Preview_Still_Reports_A_Different_Picture_As_An_Update()
        {
            var shop = new List<CatalogProductRecord>
            {
                Product("p-1", "أرز", 10m, imageUrl: "/home/shop/pictures/bag.jpg"),
            };
            var csv = "name_ar,price,image\r\nأرز,10,box.jpg\r\n";
            var options = new ImportOptions { ImageFiles = new List<string> { "bag.jpg", "box.jpg" } };
            var preview = CatalogImportRunner.Preview(csv, shop, options);
            Assert.Equal(ImportRowState.Update, preview.Rows[0].State);
            Assert.Equal("image", preview.Rows[0].Changes[0].Field);
        }

        [Fact]
        public void Preview_Does_Not_Read_A_Stored_Link_By_Its_Last_Segment()
        {
            // A link is a link. "https://cdn.example/bag.jpg" is not the folder's bag.jpg, and
            // treating it as one would hide a real change.
            var shop = new List<CatalogProductRecord>
            {
                Product("p-1", "أرز", 10m, imageUrl: "https://cdn.example/bag.jpg"),
            };
            var csv = "name_ar,price,image\r\nأرز,10,bag.jpg\r\n";
            var options = new ImportOptions { ImageFiles = new List<string> { "bag.jpg" } };
            var preview = CatalogImportRunner.Preview(csv, shop, options);
            Assert.Equal(ImportRowState.Update, preview.Rows[0].State);
        }

        private sealed class RecordingSink : ICatalogImportSink
        {
            public readonly List<ImportRow> Created = new List<ImportRow>();
            public readonly List<string> Updated = new List<string>();
            public bool Began, Committed, RolledBack;
            private readonly List<CatalogProductRecord> _shop;

            /// <summary>The shop as apply finds it. Hand it the list the preview was built from to
            /// stand still, or a different list to stand for a catalogue that moved in between.</summary>
            public RecordingSink(List<CatalogProductRecord> shop = null)
            {
                _shop = shop ?? new List<CatalogProductRecord>();
            }

            /// <summary>What this catalogue can hold. Set it to stand for a shop whose schema has
            /// the pharmacy columns.</summary>
            public bool SupportsPharmacyColumns { get; set; }
            public bool SupportsPictureFiles { get; set; }

            public IList<CatalogProductRecord> ReadAll() { return _shop; }
            public void Begin() { Began = true; }
            public string Create(ImportRow row) { Created.Add(row); return "new-" + Created.Count; }
            public void Update(string productId, ImportRow row) { Updated.Add(productId); }
            public void Commit() { Committed = true; }
            public void Rollback() { RolledBack = true; }
        }

        /// <summary>
        /// A sink whose catalogue can hold the pharmacy columns. The cashier's own catalogue
        /// cannot, so the tests about those columns hand the preview a sink that can; every other
        /// test gets the refusal, because the list overload stands for the cashier's catalogue.
        /// </summary>
        private static RecordingSink PharmacySink(List<CatalogProductRecord> shop = null)
        {
            return new RecordingSink(shop) { SupportsPharmacyColumns = true };
        }

        // The license verdict the import judges by (1355 rebuild): the
        // gate follows the shop's approved proof, not the sink's column
        // capability. LicNow pins the verification window, not the date.
        private static readonly DateTimeOffset LicNow =
            new DateTimeOffset(2026, 12, 12, 12, 0, 0, TimeSpan.Zero);

        private static PharmacyLicenseState ApprovedProof()
        {
            return new PharmacyLicenseState
            {
                Status = "approved",
                Approved = true,
                ExpiresOn = new DateTime(2027, 6, 1),
                LastVerifiedAt = LicNow,
            };
        }

        private static PharmacyLicenseState RevokedProof()
        {
            return new PharmacyLicenseState
            {
                Status = "revoked",
                Approved = false,
                LastVerifiedAt = LicNow,
            };
        }

        private static ImportOptions Licensed()
        {
            return WithProof(ApprovedProof());
        }

        private static ImportOptions WithProof(PharmacyLicenseState state)
        {
            return new ImportOptions
            {
                PharmacyLicenseProvider = () => state,
                Clock = () => LicNow,
            };
        }

        /// <summary>A sink whose second write throws, to prove the write is one transaction.</summary>
        private sealed class FailingSink : ICatalogImportSink
        {
            public readonly List<string> Written = new List<string>();
            public bool Committed, RolledBack;
            public bool SupportsPharmacyColumns { get; set; }
            public bool SupportsPictureFiles { get; set; }
            public IList<CatalogProductRecord> ReadAll() { return new List<CatalogProductRecord>(); }
            public void Begin() { }
            public string Create(ImportRow row)
            {
                if (Written.Count >= 1) throw new System.IO.IOException("disk full");
                Written.Add("line " + row.Line);
                return "new-" + Written.Count;
            }
            public void Update(string productId, ImportRow row) { Written.Add(productId); }
            public void Commit() { Committed = true; }
            public void Rollback() { RolledBack = true; }
        }

        /// <summary>
        /// A catalogue that moves between apply's own read and the write it is about to do.
        /// First read: the shop apply decides against. Every read after that: the shop as it is
        /// when the write would land.
        /// </summary>
        private sealed class MovingSink : ICatalogImportSink
        {
            private readonly List<CatalogProductRecord> _atRead;
            private readonly List<CatalogProductRecord> _atWrite;
            public int Reads;
            public readonly List<string> Updated = new List<string>();
            public readonly List<ImportRow> Created = new List<ImportRow>();
            public bool Committed, RolledBack;
            public bool SupportsPharmacyColumns { get; set; }
            public bool SupportsPictureFiles { get; set; }

            public MovingSink(List<CatalogProductRecord> atRead, List<CatalogProductRecord> atWrite)
            {
                _atRead = atRead;
                _atWrite = atWrite;
            }

            public IList<CatalogProductRecord> ReadAll()
            {
                Reads++;
                return Reads == 1 ? _atRead : _atWrite;
            }

            public void Begin() { }
            public string Create(ImportRow row) { Created.Add(row); return "new-" + Created.Count; }
            public void Update(string productId, ImportRow row) { Updated.Add(productId); }
            public void Commit() { Committed = true; }
            public void Rollback() { RolledBack = true; }
        }

        [Fact]
        public void A_Sku_Claimed_After_The_Catalogue_Read_Refuses_The_Write_And_Names_The_Owner()
        {
            // The row names the pasta by name and carries the SKU the pasta owns. Between apply's
            // read and the write, another writer moves that SKU to the noodles. Without the
            // recheck the write lands on the pasta, and the noodles' name is what gets replaced
            // if the row's name is written - no error, no warning, the shop sells under a name it
            // never chose.
            var atRead = new List<CatalogProductRecord> { Product("p1", "مكرونة", 20m, sku: "N-1", unit: "piece") };
            var atWrite = new List<CatalogProductRecord>
            {
                Product("p1", "مكرونة", 20m, sku: null, unit: "piece"),
                Product("p2", "شعرية", 18m, sku: "n-1", unit: "piece"),
            };
            var preview = CatalogImportRunner.Preview(File(",,مكرونة,,,piece,25.00,,,,,N-1,"), atRead, null);
            var sink = new MovingSink(atRead, atWrite);

            var result = CatalogImportRunner.Apply(preview, sink, false);

            Assert.Empty(sink.Updated);
            Assert.Equal(1, result.Skipped);
            var why = string.Join(" | ", result.SkippedReasons);
            Assert.Contains("N-1", why);
            Assert.Contains("شعرية", why);
            Assert.Contains("p2", why);
        }

        [Fact]
        public void The_Same_Sku_Still_Owned_By_The_Same_Product_Writes_And_Does_Not_Refuse()
        {
            // The stored SKU differs from the file only by case: the same product, spelled twice.
            // The recheck has to read that as the product's own SKU, not as a claim by someone
            // else, or every import of a file whose SKUs were retyped in another case would stop.
            var atRead = new List<CatalogProductRecord> { Product("p1", "مكرونة", 20m, sku: "N-1", unit: "piece") };
            var atWrite = new List<CatalogProductRecord> { Product("p1", "مكرونة", 20m, sku: "n-1", unit: "piece") };
            var preview = CatalogImportRunner.Preview(File(",,مكرونة,,,piece,25.00,,,,,N-1,"), atRead, null);
            var sink = new MovingSink(atRead, atWrite);

            var result = CatalogImportRunner.Apply(preview, sink, false);

            Assert.Equal(new[] { "p1" }, sink.Updated);
            Assert.Equal(0, result.Skipped);
        }

        [Fact]
        public void Two_Products_Sharing_A_Sku_By_Case_Are_Refused_And_Both_Are_Named()
        {
            // The catalogue itself holds "abc" and "ABC" on two products, so the key the row
            // states is ambiguous before apply even starts. The refusal names both products and
            // both spellings, because "ambiguous key" tells a merchant nothing about which two
            // lines to fix.
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "مكرونة", 20m, sku: "abc", unit: "piece"),
                Product("p2", "شعرية", 18m, sku: "ABC", unit: "piece"),
            };
            var preview = CatalogImportRunner.Preview(File(",,مكرونة,,,piece,25.00,,,,,ABC,"), shop, null);
            var row = preview.Rows[0];

            Assert.Equal(ImportRowState.Rejected, row.State);
            Assert.Contains("مكرونة", row.Reason);
            Assert.Contains("شعرية", row.Reason);
            Assert.Contains("abc", row.Reason);
            Assert.Contains("ABC", row.Reason);
        }

        // ---- reading the file

        [Fact]
        public void A_Bom_On_The_Header_Is_Stripped_So_The_First_Column_Is_Still_Found()
        {
            // The BOM lands on the first header name. With it left in place the file has no
            // item_id column at all, so the row cannot be matched by its own id - the key a
            // rename cannot take away - and it would land as a second, duplicate product.
            var shop = new List<CatalogProductRecord> { Product("p1", "طماطم", 12.5m, unit: "kg", stock: 40m) };
            var text = "\uFEFF" + File("p1,,طماطم بلدي,,خضروات,kg,12.50,,40,,,,");
            var preview = CatalogImportRunner.Preview(text, shop, null);
            Assert.Equal(0, preview.NewCount);
            Assert.Equal(1, preview.UpdateCount);
        }

        [Fact]
        public void A_Quoted_Name_Keeps_Its_Comma_And_A_Doubled_Quote()
        {
            var text = File(",,\"أرز مصري، ١ كجم\",,بقالة,pack,28.00,,120,,,,");
            var preview = CatalogImportRunner.Preview(text, null, null);
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal("أرز مصري، ١ كجم", preview.Rows[0].NameAr);
        }

        [Fact]
        public void A_File_With_No_Price_Column_Is_Refused_As_A_File()
        {
            var ex = Assert.Throws<CatalogImportFormatException>(() =>
                CatalogImportRunner.Preview("barcode,name_ar\r\n1,طماطم\r\n", null, null));
            Assert.Contains("price", ex.Message);
        }

        // ---- a blank cell is not a value

        [Fact]
        public void A_Blank_Price_On_A_New_Row_Rejects_It_And_Names_The_Line()
        {
            var preview = CatalogImportRunner.Preview(
                File(",,طماطم,Tomato,خضروات,kg,,,,,,", ",,بطاطس,Potato,خضروات,kg,9.00,,60,,,,"), null, null);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Equal(1, preview.NewCount);
            Assert.Equal(2, preview.RejectedRows[0].Line);
            Assert.Contains("سعر", preview.RejectedRows[0].Reason);
        }

        [Fact]
        public void A_Blank_Price_On_An_Update_Row_Is_Not_A_Rejection()
        {
            var shop = new List<CatalogProductRecord> { Product("p1", "طماطم", 12.5m, barcode: "6220001") };
            var preview = CatalogImportRunner.Preview(File(",,طماطم,,,,,,,,,"), shop, null);
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.UnchangedCount);
        }

        [Fact]
        public void A_Blank_Stock_On_A_New_Row_Leaves_Stock_Untracked_And_The_Preview_Says_So()
        {
            var preview = CatalogImportRunner.Preview(File(",,طماطم,Tomato,خضروات,kg,12.50,,,,"), null, null);
            var row = preview.Rows[0];
            Assert.Equal(ImportRowState.New, row.State);
            Assert.Null(row.Stock);            // never zero: zero is a claim the file did not make
            Assert.True(row.StockUntracked);
            Assert.Equal(1, preview.NewWithoutStock);
        }

        [Fact]
        public void A_Blank_Cell_On_An_Update_Row_Never_Blanks_The_Product()
        {
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, barcode: "6220001", category: "خضروات", stock: 40m),
            };
            var preview = CatalogImportRunner.Preview(File(",,طماطم,,,,,,,,,"), shop, null);
            Assert.Equal(ImportRowState.Unchanged, preview.Rows[0].State);
            Assert.Empty(preview.Rows[0].Changes);
        }

        // ---- what is rejected, and why

        [Fact]
        public void A_Barcode_Twice_In_The_File_Rejects_Both_Rows()
        {
            var preview = CatalogImportRunner.Preview(File(
                ",6220001,طماطم,,خضروات,kg,12.50,,40,,,,",
                ",6220001,بطاطس,,خضروات,kg,9.00,,60,,,,"), null, null);
            Assert.Equal(2, preview.RejectedCount);
            Assert.Contains("متكرر", preview.Rows[0].Reason);
            Assert.Contains("متكرر", preview.Rows[1].Reason);
        }

        [Fact]
        public void A_Sku_Twice_In_The_File_Rejects_Both_Rows_And_Names_The_Other_Line()
        {
            // The sku is the product's identity in the shop. Two different names wearing one
            // sku used to preview as two new products, then apply as one: the second row
            // adopted the product the first had just created and overwrote it. Case does not
            // tell them apart either - the shop index reads sku case-insensitively.
            var preview = CatalogImportRunner.Preview(File(
                ",,طماطم,,خضروات,kg,12.50,,40,,,SKU-1,",
                ",,بطاطس,,خضروات,kg,9.00,,60,,,sku-1,"), null, null);
            Assert.Equal(2, preview.RejectedCount);
            Assert.Equal(0, preview.NewCount);
            Assert.Contains("الـ sku SKU-1 متكرر", preview.Rows[0].Reason);
            Assert.Contains("السطر 3", preview.Rows[0].Reason);
            Assert.Contains("الـ sku sku-1 متكرر", preview.Rows[1].Reason);
            Assert.Contains("السطر 2", preview.Rows[1].Reason);

            var sink = new RecordingSink();
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.False(result.Applied);
            Assert.Empty(sink.Created);
            Assert.Equal(2, result.Skipped);
        }

        [Fact]
        public void An_Item_Id_And_A_Barcode_Naming_Two_Products_Rejects_The_Row()
        {
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, barcode: "6220001"),
                Product("p2", "بطاطس", 9m, barcode: "6220002"),
            };
            var preview = CatalogImportRunner.Preview(File("p1,6220002,طماطم,,,kg,13.00,,,,"), shop, null);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Contains("صنفين مختلفين", preview.Rows[0].Reason);
        }

        [Fact]
        public void A_Name_Matching_Two_Products_Is_Rejected_Not_Guessed()
        {
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "لبن", 20m, barcode: "111"),
                Product("p2", "لبن", 22m, barcode: "222"),
            };
            var preview = CatalogImportRunner.Preview(File(",,لبن,,ألبان,piece,21.00,,,,"), shop, null);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Contains("أكتر من صنف", preview.Rows[0].Reason);
        }

        [Fact]
        public void An_Item_Id_That_Is_Not_In_This_Shop_Rejects_The_Row()
        {
            var shop = new List<CatalogProductRecord> { Product("p1", "طماطم", 12.5m) };
            var preview = CatalogImportRunner.Preview(File("p9,,طماطم,,,kg,12.50,,,,"), shop, null);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Contains("مش صنف في المتجر", preview.Rows[0].Reason);
        }

        [Fact]
        public void An_Unknown_Unit_Rejects_The_Row()
        {
            var preview = CatalogImportRunner.Preview(File(",,طماطم,,,kilo,12.50,,,,"), null, null);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Contains("الوحدة", preview.Rows[0].Reason);
        }

        [Fact]
        public void Fractional_Stock_Needs_A_Weight_Or_A_Volume_Unit()
        {
            var pieces = CatalogImportRunner.Preview(File(",,طماطم,,,piece,12.50,,2.5,,,,"), null, null);
            Assert.Equal(1, pieces.RejectedCount);
            Assert.Contains("كسور", pieces.Rows[0].Reason);

            var kilos = CatalogImportRunner.Preview(File(",,لحم,,لحوم,kg,340.00,,12.5,,,,"), null, null);
            Assert.Equal(0, kilos.RejectedCount);
            Assert.Equal(12.5m, kilos.Rows[0].Stock);
        }

        [Fact]
        public void A_Price_That_Is_Not_A_Number_Rejects_And_Is_Not_Read_As_Zero()
        {
            var preview = CatalogImportRunner.Preview(File(",,طماطم,,,kg,12.5.0,,,,"), null, null);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Null(preview.Rows[0].Price);
            Assert.Contains("مش رقم", preview.Rows[0].Reason);
        }

        [Fact]
        public void A_Sku_Used_By_Another_Product_Rejects_The_Row()
        {
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, barcode: "6220001"),
                Product("p2", "بطاطس", 9m, barcode: "6220002", sku: "SKU-9"),
            };
            var preview = CatalogImportRunner.Preview(File("p1,,طماطم,,,kg,13.00,,,,,SKU-9,"), shop, null);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Contains("مستخدم لصنف تاني", preview.Rows[0].Reason);
        }

        // ---- pictures

        [Fact]
        public void A_Named_Picture_That_Is_Not_In_The_Folder_Rejects_The_Row()
        {
            var opts = new ImportOptions { ImageFiles = new List<string> { "potato.jpg" } };
            var preview = CatalogImportRunner.Preview(File(",,طماطم,,,kg,12.50,,40,tomato.jpg,,,"), null, opts);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Contains("فولدر الصور", preview.Rows[0].Reason);
        }

        [Fact]
        public void A_Picture_In_The_Wrong_Format_Rejects_The_Row()
        {
            var opts = new ImportOptions { ImageFiles = new List<string> { "tomato.bmp" } };
            var preview = CatalogImportRunner.Preview(File(",,طماطم,,,kg,12.50,,40,tomato.bmp,,,"), null, opts);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Contains(".jpg", preview.Rows[0].Reason);
        }

        [Fact]
        public void A_Blank_Picture_Cell_Falls_Through_To_The_Barcode_Then_The_Sku()
        {
            var opts = new ImportOptions { ImageFiles = new List<string> { "6220001.png", "SKU-1.jpg" } };
            var byBarcode = CatalogImportRunner.Preview(File(",6220001,طماطم,,,kg,12.50,,40,,,,"), null, opts);
            Assert.Equal("6220001.png", byBarcode.Rows[0].ImageRef);
            Assert.Equal("barcode-file", byBarcode.Rows[0].ImageSource);

            var bySku = CatalogImportRunner.Preview(File(",,طماطم,,,kg,12.50,,40,,,SKU-1,"), null, opts);
            Assert.Equal("SKU-1.jpg", bySku.Rows[0].ImageRef);
            Assert.Equal("sku-file", bySku.Rows[0].ImageSource);
        }

        [Fact]
        public void A_Link_Wins_Over_A_File_And_A_Non_Http_Link_Is_Rejected()
        {
            var opts = new ImportOptions { ImageFiles = new List<string> { "tomato.jpg" } };
            var linked = CatalogImportRunner.Preview(
                File(",,طماطم,,,kg,12.50,,40,tomato.jpg,https://cdn.example.com/t.jpg,"), null, opts);
            Assert.Equal("https://cdn.example.com/t.jpg", linked.Rows[0].ImageRef);
            Assert.Equal("link", linked.Rows[0].ImageSource);

            var bad = CatalogImportRunner.Preview(File(",,طماطم,,,kg,12.50,,40,,tomato.jpg,"), null, opts);
            Assert.Equal(1, bad.RejectedCount);
            Assert.Contains("لينك http", bad.Rows[0].Reason);
        }

        // ---- categories

        [Fact]
        public void The_Preview_Names_The_Categories_The_File_Introduces()
        {
            var shop = new List<CatalogProductRecord> { Product("p1", "طماطم", 12.5m, category: "خضروات") };
            var preview = CatalogImportRunner.Preview(File(
                ",,بطاطس,,خضروات,kg,9.00,,60,,,,",
                ",,لبن,,ألبان,pack,20.00,,10,,,,",
                ",,جبن,,ألبان,pack,60.00,,5,,,,"), shop, null);
            Assert.Equal(new[] { "ألبان" }, preview.NewCategories);
        }

        // ---- apply

        [Fact]
        public void Apply_Writes_Nothing_When_One_Row_Is_Rejected()
        {
            var preview = CatalogImportRunner.Preview(File(
                ",,طماطم,,,kg,12.50,,40,,,,",
                ",,بطاطس,,,kg,abc,,60,,,,"), null, null);
            var sink = new RecordingSink();
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.False(result.Applied);
            Assert.Empty(sink.Created);
            Assert.Equal(1, result.Skipped);
            Assert.Contains("السطر 3", result.SkippedReasons[0]);
        }

        [Fact]
        public void Apply_With_A_Partial_Import_Writes_The_Good_Rows_And_Says_What_It_Skipped()
        {
            var preview = CatalogImportRunner.Preview(File(
                ",,طماطم,,,kg,12.50,,40,,,,",
                ",,بطاطس,,,kg,abc,,60,,,,",
                ",,لبن,,,pack,20.00,,10,,,,"), null, null);
            var sink = new RecordingSink();
            var result = CatalogImportRunner.Apply(preview, sink, true);
            Assert.True(result.Applied);
            Assert.Equal(2, result.Created);
            Assert.Equal(1, result.Skipped);
            Assert.Equal(2, sink.Created.Count);
            Assert.Contains("مش رقم", result.SkippedReasons[0]);
        }

        [Fact]
        public void An_Update_Names_Only_The_Fields_That_Change()
        {
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, barcode: "6220001", unit: "kg", stock: 40m, category: "خضروات"),
            };
            var preview = CatalogImportRunner.Preview(
                File("p1,6220001,طماطم,,خضروات,kg,14.00,,40,,,,"), shop, null);
            var row = preview.Rows[0];
            Assert.Equal(ImportRowState.Update, row.State);
            Assert.Single(row.Changes);
            Assert.Equal("price", row.Changes[0].Field);
            Assert.Equal("12.50", row.Changes[0].OldValue);
            Assert.Equal("14", row.Changes[0].NewValue);

            var sink = new RecordingSink(shop);
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.Equal(1, result.Updated);
            Assert.Equal("p1", sink.Updated[0]);
        }

        [Fact]
        public void An_Unchanged_Row_Is_Counted_And_Not_Written()
        {
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, barcode: "6220001", unit: "kg", stock: 40m, category: "خضروات"),
            };
            var preview = CatalogImportRunner.Preview(
                File("p1,6220001,طماطم,,خضروات,kg,12.50,,40,,,,"), shop, null);
            var sink = new RecordingSink(shop);
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.Equal(1, result.Unchanged);
            Assert.Equal(0, result.Updated);
            Assert.Empty(sink.Updated);
        }

        [Fact]
        public void A_Name_Only_Update_Row_Applies_To_The_Product_It_Names()
        {
            // No item_id, no barcode, no sku: the Arabic name is the only key. Preview used
            // to call this an update while apply looked the row up by a null key, skipped it
            // as deleted, and the new price never landed.
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, unit: "kg", stock: 40m, category: "خضروات"),
            };
            var preview = CatalogImportRunner.Preview(
                File(",,طماطم,,خضروات,kg,14.00,,40,,,,"), shop, null);
            Assert.Equal(ImportRowState.Update, preview.Rows[0].State);
            Assert.Equal("name_ar", preview.Rows[0].MatchedBy);

            var sink = new RecordingSink(shop);
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.True(result.Applied);
            Assert.Equal(1, result.Updated);
            Assert.Equal(0, result.Skipped);
            Assert.Equal("p1", sink.Updated[0]);
            Assert.Equal(ImportOutcome.Updated, result.Outcomes[0].Outcome);
        }

        [Fact]
        public void A_Name_Only_Unchanged_Row_Applies_As_Unchanged_Not_Skipped()
        {
            // The same file sent again is the idempotence promise: a barcode-less product
            // matched by name alone reads unchanged, and apply must agree instead of
            // reporting the product gone.
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, unit: "kg", stock: 40m, category: "خضروات"),
            };
            var preview = CatalogImportRunner.Preview(
                File(",,طماطم,,خضروات,kg,12.50,,40,,,,"), shop, null);
            Assert.Equal(ImportRowState.Unchanged, preview.Rows[0].State);
            Assert.Equal("name_ar", preview.Rows[0].MatchedBy);

            var sink = new RecordingSink(shop);
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.True(result.Applied);
            Assert.Equal(1, result.Unchanged);
            Assert.Equal(0, result.Updated);
            Assert.Equal(0, result.Skipped);
            Assert.Empty(sink.Updated);
            Assert.Equal(ImportOutcome.Unchanged, result.Outcomes[0].Outcome);
        }

        [Fact]
        public void A_Row_That_Changes_An_Existing_Products_Barcode_Is_An_Update()
        {
            // The row matches by item_id, and every other field agrees. Only the barcode
            // differs - and it was the one field Compare never looked at, so this came back
            // Unchanged and the shop kept a product it could no longer scan.
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, barcode: "6220001", unit: "kg", stock: 40m, category: "خضروات"),
            };
            var preview = CatalogImportRunner.Preview(
                File("p1,9999999,طماطم,,خضروات,kg,12.50,,40,,,,"), shop, null);
            var row = preview.Rows[0];
            Assert.Equal(ImportRowState.Update, row.State);
            Assert.Single(row.Changes);
            Assert.Equal("barcode", row.Changes[0].Field);
            Assert.Equal("6220001", row.Changes[0].OldValue);
            Assert.Equal("9999999", row.Changes[0].NewValue);
        }

        [Fact]
        public void A_Row_That_Gives_An_Existing_Product_Its_First_Barcode_Is_An_Update()
        {
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, unit: "kg", stock: 40m, category: "خضروات"),
            };
            var preview = CatalogImportRunner.Preview(
                File("p1,5550001,طماطم,,خضروات,kg,12.50,,40,,,,"), shop, null);
            Assert.Equal(ImportRowState.Update, preview.Rows[0].State);
            Assert.Equal("barcode", preview.Rows[0].Changes[0].Field);
            Assert.Null(preview.Rows[0].Changes[0].OldValue);
            Assert.Equal("5550001", preview.Rows[0].Changes[0].NewValue);
        }

        [Fact]
        public void A_Blank_Barcode_Cell_On_An_Update_Row_Leaves_The_Barcode_Alone()
        {
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, barcode: "6220001", unit: "kg", stock: 40m, category: "خضروات"),
            };
            var preview = CatalogImportRunner.Preview(
                File("p1,,طماطم,,خضروات,kg,12.50,,40,,,,"), shop, null);
            Assert.Equal(ImportRowState.Unchanged, preview.Rows[0].State);
        }

        [Fact]
        public void Every_Field_A_Row_Can_Fill_Shows_Up_As_A_Change()
        {
            var cases = new[]
            {
                new[] { "barcode", "p1,9999999,طماطم,Tomato,خضروات,kg,12.50,,40,,,SKU-1,1" },
                new[] { "name_ar", "p1,6220001,طماطم بلدي,Tomato,خضروات,kg,12.50,,40,,,SKU-1,1" },
                new[] { "name_en", "p1,6220001,طماطم,Tomatoes,خضروات,kg,12.50,,40,,,SKU-1,1" },
                new[] { "category", "p1,6220001,طماطم,Tomato,فواكه,kg,12.50,,40,,,SKU-1,1" },
                new[] { "unit", "p1,6220001,طماطم,Tomato,خضروات,piece,12.50,,40,,,SKU-1,1" },
                new[] { "price", "p1,6220001,طماطم,Tomato,خضروات,kg,13.00,,40,,,SKU-1,1" },
                new[] { "compare_at_price", "p1,6220001,طماطم,Tomato,خضروات,kg,12.50,15.00,40,,,SKU-1,1" },
                new[] { "stock", "p1,6220001,طماطم,Tomato,خضروات,kg,12.50,,41,,,SKU-1,1" },
                new[] { "sku", "p1,6220001,طماطم,Tomato,خضروات,kg,12.50,,40,,,SKU-2,1" },
                new[] { "available", "p1,6220001,طماطم,Tomato,خضروات,kg,12.50,,40,,,SKU-1,0" },
                new[] { "image", "p1,6220001,طماطم,Tomato,خضروات,kg,12.50,,40,tomato.jpg,,SKU-1,1" },
            };
            var opts = new ImportOptions { ImageFiles = new List<string> { "tomato.jpg" } };
            foreach (var c in cases)
            {
                var shop = new List<CatalogProductRecord>
                {
                    Product("p1", "طماطم", 12.5m, barcode: "6220001", sku: "SKU-1", unit: "kg",
                        stock: 40m, category: "خضروات", nameEn: "Tomato"),
                };
                var preview = CatalogImportRunner.Preview(File(c[1]), shop, opts);
                var row = preview.Rows[0];
                Assert.True(row.State == ImportRowState.Update, "changing " + c[0] + " did not make the row an update: " + row.State + " / " + row.Reason);
                Assert.True(row.Changes.Count == 1, "changing " + c[0] + " produced " + row.Changes.Count + " changes");
                Assert.True(row.Changes[0].Field == c[0], "changing " + c[0] + " was reported as " + row.Changes[0].Field);
            }
        }

        [Fact]
        public void Every_Pharmacy_Column_A_Row_Can_Fill_Shows_Up_As_A_Change()
        {
            var header = Header + ",scientific_name,form,concentration,pack_size,prescription";
            var values = new[]
            {
                new[] { "scientific_name", "Paracetamol" },
                new[] { "form", "tablet" },
                new[] { "concentration", "500mg" },
                new[] { "pack_size", "24 tablets" },
                new[] { "prescription", "1" },
            };
            foreach (var v in values)
            {
                var shop = new List<CatalogProductRecord>
                {
                    Product("p1", "بنادول", 45m, barcode: "6220001", unit: "pack", stock: 60m,
                        category: "مسكنات", nameEn: "Panadol"),
                };
                shop[0].Extras = new Dictionary<string, string>();
                shop[0].IsMedicine = true;
                var line = "p1,6220001,بنادول,Panadol,مسكنات,pack,45.00,,60,,,,";
                foreach (var other in values)
                {
                    if (other[0] == v[0]) line += "," + v[1];
                    else { line += "," + other[1]; shop[0].Extras[other[0]] = other[1]; }
                }
                var preview = CatalogImportRunner.PreviewWithSink(header + "\r\n" + line + "\r\n", PharmacySink(shop), Licensed());
                var row = preview.Rows[0];
                Assert.True(row.State == ImportRowState.Update, "changing " + v[0] + " did not make the row an update: " + row.State + " / " + row.Reason);
                Assert.True(row.Changes.Count == 1, "changing " + v[0] + " produced " + row.Changes.Count + " changes");
                Assert.True(row.Changes[0].Field == v[0], "changing " + v[0] + " was reported as " + row.Changes[0].Field);
            }
        }

        // ---- the real thing: a few hundred rows

        [Fact]
        public void Three_Hundred_Rows_With_Twenty_Bad_Ones_Are_Read_Judged_And_Applied()
        {
            var sb = new StringBuilder();
            sb.Append(Header).Append("\r\n");
            var bad = new HashSet<int>();
            for (int i = 1; i <= 300; i++)
            {
                var barcode = "6221" + i.ToString("D7");
                var name = "صنف رقم " + i.ToString();
                var price = (5 + (i % 97)).ToString("0.00") ;
                string line;
                if (i % 25 == 0)            // 12 rows: a price that is not a number
                {
                    line = "," + barcode + "," + name + ",Item " + i + ",بقالة,piece,abc,," + (i % 50) + ",,,,";
                    bad.Add(i + 1);         // +1: the header is line 1
                }
                else if (i % 30 == 0 && i % 25 != 0)   // rows with a fractional count
                {
                    line = "," + barcode + "," + name + ",Item " + i + ",بقالة,piece," + price + ",,2.5,,,,";
                    bad.Add(i + 1);
                }
                else
                {
                    line = "," + barcode + "," + name + ",Item " + i + ",بقالة,piece," + price + ",," + (i % 50) + ",,,,";
                }
                sb.Append(line).Append("\r\n");
            }
            var text = sb.ToString();

            var preview = CatalogImportRunner.Preview(text, null, null);
            Assert.Equal(300, preview.Rows.Count);
            Assert.Equal(20, preview.RejectedCount);
            Assert.Equal(280, preview.NewCount);
            Assert.Equal(0, preview.UpdateCount);
            foreach (var line in bad)
            {
                Assert.Contains(preview.RejectedRows, r => r.Line == line);
            }

            // nothing is written until the shop accepts a partial import
            var strict = new RecordingSink();
            var refused = CatalogImportRunner.Apply(preview, strict, false);
            Assert.False(refused.Applied);
            Assert.Empty(strict.Created);
            Assert.Equal(20, refused.Skipped);

            var partial = new RecordingSink();
            var applied = CatalogImportRunner.Apply(preview, partial, true);
            Assert.True(applied.Applied);
            Assert.Equal(280, applied.Created);
            Assert.Equal(20, applied.Skipped);
            Assert.Equal(20, applied.SkippedReasons.Count);
            Assert.Equal(280, partial.Created.Count);
            Assert.All(partial.Created, r => Assert.Equal(ImportRowState.New, r.State));

            // re-importing the same file now updates what it created, and changes nothing
            var shop = new List<CatalogProductRecord>();
            foreach (var row in partial.Created)
                shop.Add(Product("id-" + row.Line, row.NameAr, row.Price.Value, barcode: row.Barcode,
                    unit: row.Unit, stock: row.Stock, category: row.Category, nameEn: row.NameEn));
            var again = CatalogImportRunner.Preview(text, shop, null);
            Assert.Equal(280, again.UnchangedCount);
            Assert.Equal(20, again.RejectedCount);
            Assert.Equal(0, again.NewCount);
        }

        // ---- the same product written twice

        // A file that names one product twice, with nothing in the row to tell the two apart,
        // used to import as two products of the same name: the shop's stock is then counted in
        // two places and its shelf holds one thing. The file is refused on both rows and the
        // preview names the other line, so the shop can fix the file and import it again.

        [Fact]
        public void A_Duplicate_Barcode_Names_The_Other_Line_Too()
        {
            // "more than once in this file" leaves the shop to search five hundred rows for the
            // other one. The refusal has to name it the way the duplicate-name refusal does, because
            // printing a line number is only worth it if he can go straight to it.
            var text = File(
                ",6220009,شاي,Tea,بقالة,piece,20.00,,10,,,1",
                ",6220009,سكر,Sugar,بقالة,piece,15.00,,10,,,1");
            var preview = CatalogImportRunner.Preview(text, null, null);
            Assert.Equal(2, preview.RejectedCount);
            Assert.Contains("موجود كمان في السطر", preview.Rows[0].Reason);
            Assert.Contains("السطر 3", preview.Rows[0].Reason);
            Assert.Contains("السطر 2", preview.Rows[1].Reason);
        }

        [Fact]
        public void Two_Rows_With_The_Same_Name_And_No_Barcode_Refuse_The_File_And_Name_Both_Lines()
        {
            var text = File(
                ",,شاي العروسة,,بقالة,piece,20.00,,10,,,,",
                ",,شاي العروسة,,بقالة,piece,22.00,,5,,,,");
            var preview = CatalogImportRunner.Preview(text, null, null);

            Assert.Equal(2, preview.RejectedCount);
            Assert.Equal(0, preview.NewCount);
            Assert.Contains("الصنف ده متكرر مرتين", preview.Rows[0].Reason);
            Assert.Contains("حدد الباركود أو غيّر الاسم", preview.Rows[0].Reason);
            Assert.Contains("السطر 3", preview.Rows[0].Reason);
            Assert.Contains("السطر 2", preview.Rows[1].Reason);

            // and the file is refused as a file: nothing is written
            var sink = new RecordingSink();
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.False(result.Applied);
            Assert.Empty(sink.Created);
            Assert.Equal(2, result.Skipped);
        }

        [Fact]
        public void The_Same_Name_With_Different_Barcodes_Is_Two_Products()
        {
            var text = File(
                ",6221001,شاي العروسة,,بقالة,piece,20.00,,10,,,,",
                ",6221002,شاي العروسة,,بقالة,piece,22.00,,5,,,,");
            var preview = CatalogImportRunner.Preview(text, null, null);
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(2, preview.NewCount);
        }

        [Fact]
        public void The_Same_Name_With_One_Barcode_And_One_Blank_Is_Still_The_Same_Product_Twice()
        {
            // One row carrying a barcode does not tell the pair apart: the other row has nothing
            // to be matched by, so it lands as a second product of the same name.
            var text = File(
                ",6221001,شاي العروسة,,بقالة,piece,20.00,,10,,,,",
                ",,شاي العروسة,,بقالة,piece,22.00,,5,,,,");
            var preview = CatalogImportRunner.Preview(text, null, null);
            Assert.Equal(2, preview.RejectedCount);
            Assert.Equal(0, preview.NewCount);
        }

        [Fact]
        public void The_Same_Name_With_A_Different_Unit_Is_Two_Products_And_Says_So()
        {
            // A kilo of rice and a bag of rice share a name and are two products. Refusing this
            // file would teach the shop to stop importing its real catalogue.
            var text = File(
                ",,أرز مصري,,بقالة,kg,28.00,,12.5,,,,",
                ",,أرز مصري,,بقالة,pack,120.00,,4,,,,");
            var preview = CatalogImportRunner.Preview(text, null, null);
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(2, preview.NewCount);
            Assert.Equal("kg", preview.Rows[0].Unit);
            Assert.Equal("pack", preview.Rows[1].Unit);
        }

        [Fact]
        public void The_Same_Name_With_A_Different_Pack_Size_Is_Two_Products()
        {
            var header = Header + ",scientific_name,form,concentration,pack_size,prescription";
            var text = header + "\r\n"
                + ",,باراسيتامول,,دواء,pack,15.00,,20,,,,,Paracetamol,tablet,500 mg,24 tablets,0\r\n"
                + ",,باراسيتامول,,دواء,pack,25.00,,20,,,,,Paracetamol,tablet,500 mg,48 tablets,0\r\n";
            var preview = CatalogImportRunner.PreviewWithSink(text, PharmacySink(), Licensed());
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(2, preview.NewCount);
        }

        [Fact]
        public void Two_Update_Rows_For_The_Same_Product_Are_Refused_Rather_Than_Last_One_Wins()
        {
            // Both rows name the same product by item_id with two different prices. Importing
            // both would let whichever row is later win without the shop being told.
            var shop = new List<CatalogProductRecord> { Product("p1", "شاي العروسة", 20m, unit: "piece", stock: 10m) };
            var text = File(
                "p1,,شاي العروسة,,بقالة,piece,20.00,,10,,,,",
                "p1,,شاي العروسة,,بقالة,piece,25.00,,10,,,,");
            var preview = CatalogImportRunner.Preview(text, shop, null);
            Assert.Equal(2, preview.RejectedCount);
            Assert.Equal(0, preview.UpdateCount);
            Assert.Contains("الصنف ده متكرر مرتين", preview.Rows[0].Reason);
        }

        [Fact]
        public void Two_Rows_With_The_Same_Name_And_Different_Item_Ids_Are_Two_Products()
        {
            // The shop already holds two products under one name and the file names both by the
            // id a rename cannot take away. That is not the same product twice.
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "شاي العروسة", 20m, unit: "piece", stock: 10m, category: "بقالة"),
                Product("p2", "شاي العروسة", 22m, unit: "piece", stock: 5m, category: "بقالة"),
            };
            var text = File(
                "p1,,شاي العروسة,,بقالة,piece,20.00,,10,,,,",
                "p2,,شاي العروسة,,بقالة,piece,22.00,,5,,,,");
            var preview = CatalogImportRunner.Preview(text, shop, null);
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(2, preview.UnchangedCount);
        }

        [Fact]
        public void The_Duplicate_Name_Is_Matched_After_Normalising_So_A_Double_Space_Is_The_Same_Name()
        {
            var text = File(
                ",,شاي  العروسة,,بقالة,piece,20.00,,10,,,,",
                ",,شاي العروسة,,بقالة,piece,22.00,,5,,,,");
            var preview = CatalogImportRunner.Preview(text, null, null);
            Assert.Equal(2, preview.RejectedCount);
            Assert.Equal(0, preview.NewCount);
        }

        [Fact]
        public void A_Re_Import_Of_The_Two_Unit_Rows_Matches_Each_One_By_Its_Unit()
        {
            // The unit exception has to survive a second import: the two products it created share
            // a name, so the name alone names both. The row states its unit, and that is what picks
            // its own product out - otherwise the file that imported cleanly refuses itself the
            // next time the shop runs it.
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "أرز مصري", 28m, unit: "kg", stock: 12.5m, category: "بقالة"),
                Product("p2", "أرز مصري", 120m, unit: "pack", stock: 4m, category: "بقالة"),
            };
            var text = File(
                ",,أرز مصري,,بقالة,kg,28.00,,12.5,,,,",
                ",,أرز مصري,,بقالة,pack,120.00,,4,,,,");
            var preview = CatalogImportRunner.Preview(text, shop, null);
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(2, preview.UnchangedCount);
        }

        [Fact]
        public void The_Two_Unit_Rows_Apply_Each_To_Its_Own_Product()
        {
            // The ambiguous-name branch, through apply: the unit narrows each row to its own
            // product in the preview, and apply has to find that same product by the name
            // key - one row updates, the other is unchanged, neither is skipped as deleted.
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "أرز مصري", 28m, unit: "kg", stock: 12.5m, category: "بقالة"),
                Product("p2", "أرز مصري", 120m, unit: "pack", stock: 4m, category: "بقالة"),
            };
            var text = File(
                ",,أرز مصري,,بقالة,kg,30.00,,12.5,,,,",
                ",,أرز مصري,,بقالة,pack,120.00,,4,,,,");
            var preview = CatalogImportRunner.Preview(text, shop, null);
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(ImportRowState.Update, preview.Rows[0].State);
            Assert.Equal(ImportRowState.Unchanged, preview.Rows[1].State);
            Assert.Equal("name_ar", preview.Rows[0].MatchedBy);
            Assert.Equal("name_ar", preview.Rows[1].MatchedBy);
            Assert.Equal("p1", preview.Rows[0].ProductId);
            Assert.Equal("p2", preview.Rows[1].ProductId);

            var sink = new RecordingSink(shop);
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.True(result.Applied);
            Assert.Equal(1, result.Updated);
            Assert.Equal(1, result.Unchanged);
            Assert.Equal(0, result.Skipped);
            Assert.Equal("p1", sink.Updated[0]);
        }

        [Fact]
        public void A_Row_That_States_No_Unit_Is_Still_Refused_When_The_Shop_Holds_The_Name_Twice()
        {
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "أرز مصري", 28m, unit: "kg", stock: 12.5m, category: "بقالة"),
                Product("p2", "أرز مصري", 120m, unit: "pack", stock: 4m, category: "بقالة"),
            };
            var text = File(",,أرز مصري,,بقالة,,30.00,,,,,,");
            var preview = CatalogImportRunner.Preview(text, shop, null);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Contains("أكتر من صنف", preview.Rows[0].Reason);
        }

        [Fact]
        public void A_Row_That_States_Its_Pack_Size_Is_Matched_To_The_Product_Of_That_Size()
        {
            var small = Product("p1", "باراسيتامول", 15m, unit: "pack", stock: 20m, category: "دواء");
            small.Extras = new Dictionary<string, string>
                { { "scientific_name", "Paracetamol" }, { "form", "tablet" }, { "concentration", "500 mg" },
                  { "pack_size", "24 tablets" }, { "prescription", "0" } };
            var large = Product("p2", "باراسيتامول", 25m, unit: "pack", stock: 20m, category: "دواء");
            large.Extras = new Dictionary<string, string>
                { { "scientific_name", "Paracetamol" }, { "form", "tablet" }, { "concentration", "500 mg" },
                  { "pack_size", "48 tablets" }, { "prescription", "0" } };
            small.IsMedicine = true;
            large.IsMedicine = true;
            var shop = new List<CatalogProductRecord> { small, large };

            var header = Header + ",scientific_name,form,concentration,pack_size,prescription";
            var text = header + "\r\n"
                + ",,باراسيتامول,,دواء,pack,25.00,,20,,,,,Paracetamol,tablet,500 mg,48 tablets,0\r\n";
            var preview = CatalogImportRunner.PreviewWithSink(text, PharmacySink(shop), Licensed());
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.UnchangedCount);
            Assert.Equal("p2", preview.Rows[0].ProductId);
        }

        [Fact]
        public void A_Name_Used_Once_Is_Not_Touched_By_The_Duplicate_Rule()
        {
            var text = File(
                ",,شاي العروسة,,بقالة,piece,20.00,,10,,,,",
                ",,سكر ناعم,,بقالة,kg,26.00,,30,,,,");
            var preview = CatalogImportRunner.Preview(text, null, null);
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(2, preview.NewCount);
        }

        // ---- the apply contract: what apply does when the catalogue moved

        [Fact]
        public void A_Product_That_Appeared_Between_Preview_And_Apply_Is_Adopted_Not_Created()
        {
            // The preview said new. Another till created the product in between, so creating it
            // again would put the same barcode in the shop twice.
            var preview = CatalogImportRunner.Preview(File(",6220777,شاي العروسة,,بقالة,piece,20.00,,10,,,,"), null, null);
            Assert.Equal(1, preview.NewCount);

            var sink = new RecordingSink(new List<CatalogProductRecord>
            {
                Product("p9", "شاي العروسة", 20m, barcode: "6220777", unit: "piece", stock: 10m, category: "بقالة"),
            });
            var result = CatalogImportRunner.Apply(preview, sink, false);

            Assert.Equal(0, result.Created);
            Assert.Equal(1, result.Adopted);
            Assert.Empty(sink.Created);
            Assert.Equal(ImportOutcome.Adopted, result.Outcomes[0].Outcome);
            Assert.Equal("p9", result.Outcomes[0].ProductId);
        }

        [Fact]
        public void A_Product_Deleted_Between_Preview_And_Apply_Is_Skipped_And_Not_Recreated()
        {
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, barcode: "6220001", unit: "kg", stock: 40m, category: "خضروات"),
            };
            var preview = CatalogImportRunner.Preview(
                File("p1,6220001,طماطم,,خضروات,kg,14.00,,40,,,,"), shop, null);
            Assert.Equal(1, preview.UpdateCount);

            var sink = new RecordingSink(new List<CatalogProductRecord>());
            var result = CatalogImportRunner.Apply(preview, sink, false);

            Assert.Equal(0, result.Created);
            Assert.Equal(0, result.Updated);
            Assert.Equal(1, result.SkippedDeleted);
            Assert.Empty(sink.Created);
            Assert.Equal(ImportOutcome.SkippedDeleted, result.Outcomes[0].Outcome);
        }

        [Fact]
        public void A_Change_Made_Between_Preview_And_Apply_Is_Reported_With_Both_Values()
        {
            var before = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, barcode: "6220001", unit: "kg", stock: 40m, category: "خضروات"),
            };
            var preview = CatalogImportRunner.Preview(
                File("p1,6220001,طماطم,,خضروات,kg,14.00,,40,,,,"), before, null);

            // between the preview and the write, someone put the price up to 15
            var after = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 15m, barcode: "6220001", unit: "kg", stock: 40m, category: "خضروات"),
            };
            var sink = new RecordingSink(after);
            var result = CatalogImportRunner.Apply(preview, sink, false);

            Assert.Equal(1, result.UpdatedOverChange);
            Assert.Equal("p1", sink.Updated[0]);
            var outcome = result.Outcomes[0];
            Assert.Equal(ImportOutcome.UpdatedOverChange, outcome.Outcome);
            Assert.Single(outcome.Moved);
            Assert.Equal("price", outcome.Moved[0].Field);
            Assert.Equal("12.50", outcome.Moved[0].OldValue);   // what the preview showed
            Assert.Equal("15", outcome.Moved[0].NewValue);      // what the catalogue held at the write
        }

        [Fact]
        public void A_Failed_Write_Rolls_The_Whole_Thing_Back_And_Is_Not_Retried()
        {
            var preview = CatalogImportRunner.Preview(File(
                ",6220001,طماطم,,خضروات,kg,12.50,,40,,,,",
                ",6220002,بطاطس,,خضروات,kg,9.00,,60,,,,"), null, null);
            var sink = new FailingSink();
            Assert.Throws<System.IO.IOException>(() => CatalogImportRunner.Apply(preview, sink, false));
            Assert.True(sink.RolledBack);
            Assert.False(sink.Committed);
        }

        [Fact]
        public void A_Row_Matched_By_Item_Id_Is_Not_Re_Matched_By_Its_Name()
        {
            // The preview matched the row by item_id. At the write the product is gone, and a
            // different product happens to wear the same name. Falling back to the name would
            // land the row on a product the merchant never saw.
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, barcode: "6220001", unit: "kg", stock: 40m, category: "خضروات"),
            };
            var preview = CatalogImportRunner.Preview(
                File("p1,6220001,طماطم,,خضروات,kg,14.00,,40,,,,"), shop, null);

            var sink = new RecordingSink(new List<CatalogProductRecord>
            {
                Product("p2", "طماطم", 99m, unit: "kg", stock: 1m, category: "خضروات"),
            });
            var result = CatalogImportRunner.Apply(preview, sink, false);

            Assert.Equal(0, result.Updated);
            Assert.Equal(1, result.SkippedDeleted);
            Assert.Empty(sink.Updated);
        }

        [Fact]
        public void Every_Row_Of_The_File_Ends_In_Exactly_One_Outcome()
        {
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "طماطم", 12.5m, barcode: "6220001", unit: "kg", stock: 40m, category: "خضروات"),
            };
            var preview = CatalogImportRunner.Preview(File(
                "p1,6220001,طماطم,,خضروات,kg,14.00,,40,,,,",
                ",6220002,بطاطس,,خضروات,kg,9.00,,60,,,,",
                ",6220003,بصل,,خضروات,kg,سعر,,60,,,,"), shop, null);
            var sink = new RecordingSink(shop);
            var result = CatalogImportRunner.Apply(preview, sink, true);

            Assert.Equal(3, result.Outcomes.Count);
            var lines = new List<int>();
            foreach (var o in result.Outcomes) lines.Add(o.Line);
            Assert.Equal(new[] { 2, 3, 4 }, lines.ToArray());
            Assert.Equal(1, result.Updated);
            Assert.Equal(1, result.Created);
            Assert.Equal(1, result.Skipped);
            Assert.Equal(ImportOutcome.SkippedRejected, result.Outcomes[2].Outcome);
        }

        // ---- pictures, and the folder that was never asked for

        [Fact]
        public void A_Row_That_Names_A_Picture_Lands_Without_One_When_No_Folder_Was_Given()
        {
            // No folder was handed over, so there is nothing to check the name against. Rejecting
            // the row would tell the shop his file is wrong when what happened is that we never
            // asked for the folder - and the shipped grocery template would refuse itself on the
            // first import a shop ever runs.
            var preview = CatalogImportRunner.Preview(
                File(",6220001,طماطم,,خضروات,kg,12.50,,40,tomato.jpg,,1"), null, null);

            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.NewCount);
            Assert.Equal(1, preview.WarningCount);
            Assert.Equal(1, preview.NewWithoutPicture);
            Assert.Null(preview.Rows[0].ImageRef);
            Assert.Equal(1, preview.NewWithNoPicture);
            Assert.Contains("هيتحفظ من غير صورته", preview.Rows[0].Warning);
            Assert.Contains("tomato.jpg", preview.Rows[0].Warning);

            // a warning is not a rejection: the file still applies
            var sink = new RecordingSink();
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.True(result.Applied);
            Assert.Equal(1, result.Created);
        }

        [Fact]
        public void A_Picture_That_Is_Not_In_The_Folder_Is_Still_Rejected_When_The_Folder_Was_Given()
        {
            var opts = new ImportOptions { ImageFiles = new List<string> { "potato.jpg" } };
            var preview = CatalogImportRunner.Preview(
                File(",6220001,طماطم,,خضروات,kg,12.50,,40,tomato.jpg,,1"), null, opts);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Contains("فولدر الصور", preview.Rows[0].Reason);
        }

        [Fact]
        public void The_Shipped_Grocery_Template_Imports_With_No_Folder_And_Warns_About_Its_Pictures()
        {
            // The rows of pos/docs/templates/grocery.csv, as shipped: five plus the two that are
            // one product sold loose and in a bag. A shop's first act is to import this file, and
            // with no pictures folder it must import rather than refuse itself.
            var text =
                "barcode,name_ar,name_en,category,unit,price,compare_at_price,stock,image,sku,available\r\n" +
                "6221031234567,طماطم,Tomato,خضروات,kg,12.50,,40,tomato.jpg,,1\r\n" +
                "6221031234568,بطاطس,Potato,خضروات,kg,9.00,,60,potato.jpg,,1\r\n" +
                "6221031234570,أرز مصري ١ كجم,Egyptian rice 1kg,بقالة,pack,28.00,32.00,120,rice.jpg,,1\r\n" +
                "6221031234571,زيت عافية ١ لتر,Afia oil 1L,بقالة,litre,64.00,,80,,,1\r\n" +
                "6221031234572,سكر ١ كجم,Sugar 1kg,بقالة,pack,26.00,,200,,,1\r\n" +
                "6221031234573,أرز مصري,Egyptian rice (loose),بقالة,kg,28.00,,12.5,,,1\r\n" +
                "6221031234574,أرز مصري,Egyptian rice (5 kg bag),بقالة,pack,120.00,,40,,,1\r\n";

            var preview = CatalogImportRunner.Preview(text, null, null);
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(7, preview.NewCount);
            Assert.Equal(3, preview.WarningCount);
            Assert.Equal(3, preview.NewWithoutPicture);

            var sink = new RecordingSink();
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.True(result.Applied);
            Assert.Equal(7, result.Created);
        }

        // ---- the sink has the last word on what it can keep

        [Fact]
        public void A_Sink_That_Cannot_Hold_Pharmacy_Columns_Refuses_The_File_Instead_Of_Dropping_Them()
        {
            // The preview ran against a catalogue with the columns, so it said the file was fine.
            // Apply runs against the catalogue that will actually take the rows, and that one has
            // nowhere to put them. Writing the row anyway would keep a pharmacy's product with its
            // scientific name, form, concentration, pack size and prescription dropped - the exact
            // defect a preview-only refusal leaves open.
            var text = "barcode,name_ar,price,scientific_name,form,concentration,pack_size,prescription\r\n"
                + "6221031234599,بنادول 500,25.00,Paracetamol,أقراص,500mg,20,1\r\n";
            var shop = new List<CatalogProductRecord>();
            var preview = CatalogImportRunner.PreviewWithSink(text, PharmacySink(shop), Licensed());
            Assert.Equal(1, preview.NewCount);

            var sink = new RecordingSink(shop);
            var result = CatalogImportRunner.Apply(preview, sink, false, ApprovedProof(), LicNow);

            Assert.False(result.Applied);
            Assert.Empty(sink.Created);
            Assert.Equal(0, result.Created);
            Assert.Equal(1, result.Skipped);
            Assert.Contains(result.SkippedReasons, r => r.Contains("scientific_name"));
            Assert.Empty(shop);
        }

        [Fact]
        public void The_Preview_And_The_Sink_Agree_Because_They_Read_The_Same_Answer()
        {
            // Two questions, two answers, neither copied: the license
            // proof decides whether a medicine row may land at all, and
            // the sink decides whether the pharmacy columns have a home.
            // Licensed on a catalogue that holds the columns: a clean
            // import. Licensed on the till's own catalogue: the row lands
            // as medicine and the columns are named in a warning.
            // Unlicensed on either: refused.
            var text = "barcode,name_ar,price,scientific_name,form,concentration,pack_size,prescription\r\n"
                + "6221031234599,بنادول 500,25.00,Paracetamol,أقراص,500mg,20,1\r\n";

            var canHold = CatalogImportRunner.PreviewWithSink(text, PharmacySink(), Licensed());
            var cannotHold = CatalogImportRunner.PreviewWithSink(text, new RecordingSink(), Licensed());
            var unlicensed = CatalogImportRunner.PreviewWithSink(text, PharmacySink(), null);

            Assert.Empty(canHold.PharmacyColumns);
            Assert.Equal(1, canHold.NewCount);
            Assert.Equal(5, cannotHold.PharmacyColumns.Count);
            Assert.Equal(1, cannotHold.NewCount);
            Assert.Equal(1, cannotHold.WarningCount);
            Assert.Equal(0, unlicensed.NewCount);
            Assert.Equal(1, unlicensed.RejectedCount);
        }

        [Fact]
        public void A_Picture_From_The_Folder_Is_Named_As_A_Warning_And_The_Row_Still_Lands()
        {
            // The till's catalogue holds a picture link, not a file, so the copy is not there yet.
            // The row is still the product, so it lands; the door names it, so nobody finds out at
            // the till that the picture is missing.
            var text = "barcode,name_ar,price,image\r\n6221031234567,طماطم,12.50,tomato.jpg\r\n";
            var opts = new ImportOptions { ImageFiles = new List<string> { "tomato.jpg" } };

            var preview = CatalogImportRunner.PreviewWithSink(text, new RecordingSink(), opts);

            Assert.Equal(1, preview.NewCount);
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.WarningCount);
            Assert.Contains("tomato.jpg", string.Join(" ", preview.WarningRows[0].Warnings));
        }

        // ---- a pharmacy file, and the catalogue that cannot hold it

        [Fact]
        public void A_Pharmacy_File_Is_Refused_With_The_Columns_Named_And_Nothing_Is_Written()
        {
            // The cashier's catalogue has nowhere to put these five columns. Landing the rows
            // anyway would keep a pharmacy's catalogue with five of its columns dropped, and the
            // shop would never be told - so the file is refused in the same list as every other
            // rejection, in the shop's words, and nothing is written.
            var header = Header + ",scientific_name,form,concentration,pack_size,prescription";
            var text = header + "\r\n"
                + ",6221031234600,بانادول أدفانس,,مسكنات,pack,45.00,,60,,,,,Paracetamol,tablet,500mg,24 tablets,0\r\n";

            var preview = CatalogImportRunner.Preview(text, null, null);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Equal(0, preview.NewCount);
            Assert.Contains("الكاشير مش بياخد كتالوج صيدلية لسه", preview.Rows[0].Reason);
            Assert.Contains("pack_size", preview.Rows[0].Reason);
            Assert.Contains("scientific_name", preview.PharmacyColumns);

            var sink = new RecordingSink();
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.False(result.Applied);
            Assert.Empty(sink.Created);
        }

        [Fact]
        public void The_Same_Pharmacy_File_Imports_When_The_Catalogue_Can_Hold_The_Columns()
        {
            var header = Header + ",scientific_name,form,concentration,pack_size,prescription";
            var text = header + "\r\n"
                + ",6221031234600,بانادول أدفانس,,مسكنات,pack,45.00,,60,,,,,Paracetamol,tablet,500mg,24 tablets,0\r\n";
            var preview = CatalogImportRunner.PreviewWithSink(text, PharmacySink(), Licensed());
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.NewCount);
            Assert.Empty(preview.PharmacyColumns);
            Assert.True(preview.Rows[0].IsMedicine);
        }

        [Fact]
        public void A_Brand_Medicine_Row_Without_Pharmacy_Columns_Is_Refused_By_Name()
        {
            // No pharmacy columns to refuse: the name alone must refuse the
            // row, or a supplier file of brand-name medicines lands as
            // generic grocery.
            var preview = CatalogImportRunner.Preview(
                File(",6221031234601,بنادول اكسترا,,مسكنات,pack,45.00,,60,,,,1"), null, null);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Equal(0, preview.NewCount);
            Assert.Contains("بنادول اكسترا", preview.Rows[0].Reason);
            Assert.Contains("اسمه دوائي", preview.Rows[0].Reason);

            var sink = new RecordingSink();
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.False(result.Applied);
            Assert.Empty(sink.Created);
        }

        [Fact]
        public void A_Brand_Medicine_In_Name_En_Is_Refused_By_Name()
        {
            var preview = CatalogImportRunner.Preview(
                File(",6221031234602,مسكن,Panadol Extra 500,مسكنات,pack,45.00,,60,,,,1"), null, null);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Equal(0, preview.NewCount);
            Assert.Contains("Panadol Extra 500", preview.Rows[0].Reason);
        }

        [Fact]
        public void A_Brand_Medicine_Row_Imports_When_The_Catalogue_Can_Hold_Pharmacy()
        {
            var preview = CatalogImportRunner.PreviewWithSink(
                File(",6221031234601,بنادول اكسترا,,مسكنات,pack,45.00,,60,,,,1"),
                PharmacySink(), Licensed());
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.NewCount);
            Assert.True(preview.Rows[0].IsMedicine);
        }

        [Fact]
        public void A_Brand_Medicine_Previewed_Under_Approval_Is_Refused_At_Apply_When_The_Proof_Is_Revoked()
        {
            // The preview ran under an approved proof, so the brand-name
            // row previewed as new. By apply time the proof is revoked:
            // the preview's permission is not lasting, so the write is
            // refused by name instead of landing as generic grocery.
            var shop = new List<CatalogProductRecord>();
            var preview = CatalogImportRunner.PreviewWithSink(
                File(",6221031234601,بنادول اكسترا,,مسكنات,pack,45.00,,60,,,,1"),
                PharmacySink(shop), Licensed());
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.NewCount);

            var sink = new RecordingSink(shop);
            var result = CatalogImportRunner.Apply(preview, sink, false, RevokedProof(), LicNow);

            Assert.False(result.Applied);
            Assert.Empty(sink.Created);
            Assert.Empty(sink.Updated);
            Assert.Equal(0, result.Created);
            Assert.Equal(1, result.Skipped);
            Assert.Contains(result.SkippedReasons, r => r.Contains("بنادول اكسترا"));
            Assert.Contains(result.SkippedReasons, r => r.Contains("اسمه دوائي"));
            Assert.Contains(result.SkippedReasons, r => r.Contains("اتلغى"));
            Assert.Contains(result.Outcomes, o => o.Outcome == ImportOutcome.SkippedRejected);
        }

        [Fact]
        public void A_Brand_Medicine_In_Name_En_Previewed_Under_Approval_Is_Refused_At_Apply_When_The_Proof_Is_Revoked()
        {
            var shop = new List<CatalogProductRecord>();
            var preview = CatalogImportRunner.PreviewWithSink(
                File(",6221031234602,مسكن,Panadol Extra 500,مسكنات,pack,45.00,,60,,,,1"),
                PharmacySink(shop), Licensed());
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.NewCount);

            var sink = new RecordingSink(shop);
            var result = CatalogImportRunner.Apply(preview, sink, false, RevokedProof(), LicNow);

            Assert.False(result.Applied);
            Assert.Empty(sink.Created);
            Assert.Empty(sink.Updated);
            Assert.Equal(0, result.Created);
            Assert.Contains(result.SkippedReasons, r => r.Contains("Panadol Extra 500"));
            Assert.Contains(result.SkippedReasons, r => r.Contains("اسمه دوائي"));
        }

        [Fact]
        public void A_Rename_To_A_Brand_Medicine_Previewed_Under_Approval_Is_Refused_At_Apply_When_The_Proof_Is_Revoked()
        {
            // The write boundary covers updates too: renaming a grocery product to a
            // brand-name medicine must not land once the proof is gone.
            var shop = new List<CatalogProductRecord>
            {
                Product("p1", "سكر", 10m, barcode: "6221031234601", unit: "pack"),
            };
            var preview = CatalogImportRunner.PreviewWithSink(
                File(",6221031234601,بنادول اكسترا,,مسكنات,pack,45.00,,60,,,,1"),
                PharmacySink(shop), Licensed());
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.UpdateCount);

            var sink = new RecordingSink(shop);
            var result = CatalogImportRunner.Apply(preview, sink, false, RevokedProof(), LicNow);

            Assert.False(result.Applied);
            Assert.Empty(sink.Created);
            Assert.Empty(sink.Updated);
            Assert.Equal(0, result.Updated);
            Assert.Contains(result.SkippedReasons, r => r.Contains("بنادول اكسترا"));
            Assert.Contains(result.SkippedReasons, r => r.Contains("اسمه دوائي"));
        }

        [Fact]
        public void A_Brand_Medicine_Row_Still_Applies_On_A_Pharmacy_Sink()
        {
            var shop = new List<CatalogProductRecord>();
            var preview = CatalogImportRunner.PreviewWithSink(
                File(",6221031234601,بنادول اكسترا,,مسكنات,pack,45.00,,60,,,,1"),
                PharmacySink(shop), Licensed());
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.NewCount);

            var sink = PharmacySink(shop);
            var result = CatalogImportRunner.Apply(preview, sink, false, ApprovedProof(), LicNow);

            Assert.True(result.Applied);
            Assert.Equal(1, result.Created);
            Assert.Single(sink.Created);
            Assert.True(sink.Created[0].IsMedicine);
            Assert.Empty(result.SkippedReasons);
        }

        [Fact]
        public void A_Pharmacy_Category_Row_With_A_Generic_Name_Is_Refused_By_Name()
        {
            // The category declares the medicine the generic name hides:
            // category=صيدلية must refuse like a medicine name does.
            var preview = CatalogImportRunner.Preview(
                File(",6221031234603,مسكن عام,,صيدلية,pack,45.00,,60,,,,1"), null, null);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Equal(0, preview.NewCount);
            Assert.Contains("صيدلية", preview.Rows[0].Reason);

            var sink = new RecordingSink();
            var result = CatalogImportRunner.Apply(preview, sink, false);
            Assert.False(result.Applied);
            Assert.Empty(sink.Created);
        }

        [Fact]
        public void A_Pharmacy_Category_Row_Imports_When_The_Catalogue_Can_Hold_Pharmacy()
        {
            var preview = CatalogImportRunner.PreviewWithSink(
                File(",6221031234603,مسكن عام,,صيدلية,pack,45.00,,60,,,,1"),
                PharmacySink(), Licensed());
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.NewCount);
            Assert.True(preview.Rows[0].IsMedicine);
        }

        [Fact]
        public void A_Pharmacy_Category_Row_Previewed_Under_Approval_Is_Refused_At_Apply_When_The_Proof_Is_Revoked()
        {
            // The category refusal rides the same write boundary as the name
            // refusal: previewed under an approved proof, applied after
            // revocation, the row is refused by its category instead of
            // landing as generic grocery.
            var shop = new List<CatalogProductRecord>();
            var preview = CatalogImportRunner.PreviewWithSink(
                File(",6221031234603,مسكن عام,,صيدلية,pack,45.00,,60,,,,1"),
                PharmacySink(shop), Licensed());
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.NewCount);

            var sink = new RecordingSink(shop);
            var result = CatalogImportRunner.Apply(preview, sink, false, RevokedProof(), LicNow);

            Assert.False(result.Applied);
            Assert.Empty(sink.Created);
            Assert.Empty(sink.Updated);
            Assert.Contains(result.SkippedReasons, r => r.Contains("صيدلية"));
            Assert.Contains(result.SkippedReasons, r => r.Contains("تصنيفه دوائي"));
        }

        // ---- the import gate follows the license proof (1355 rebuild)

        [Fact]
        public void A_Licensed_Pharmacy_Imports_Medicine_On_The_Tills_Own_Catalogue()
        {
            // The production sink cannot hold the pharmacy columns, but
            // a name-declared medicine row carries no columns to drop:
            // under an approved proof it lands, flagged as medicine.
            var sink = new RecordingSink();
            var preview = CatalogImportRunner.PreviewWithSink(
                File(",6221031234601,بنادول اكسترا,,مسكنات,pack,45.00,,60,,,,1"),
                sink, Licensed());
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.NewCount);
            Assert.True(preview.Rows[0].IsMedicine);
            Assert.Equal(0, preview.WarningCount);

            var result = CatalogImportRunner.Apply(preview, sink, false, ApprovedProof(), LicNow);
            Assert.True(result.Applied);
            Assert.Equal(1, result.Created);
            Assert.True(sink.Created[0].IsMedicine);
        }

        [Fact]
        public void A_Licensed_Extras_Row_Lands_With_The_Columns_Named_In_A_Warning()
        {
            // The row lands as medicine; the five pharmacy columns have
            // no home in this catalogue yet, so they are named in a
            // warning on the row that lands — never dropped silently,
            // never a reason to refuse a licensed pharmacy its file.
            var header = Header + ",scientific_name,form,concentration,pack_size,prescription";
            var text = header + "\r\n"
                + ",6221031234600,بانادول أدفانس,,مسكنات,pack,45.00,,60,,,,,Paracetamol,tablet,500mg,24 tablets,0\r\n";
            var sink = new RecordingSink();
            var preview = CatalogImportRunner.PreviewWithSink(text, sink, Licensed());
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.NewCount);
            Assert.True(preview.Rows[0].IsMedicine);
            Assert.Equal(1, preview.WarningCount);
            Assert.Contains("scientific_name", preview.Rows[0].Warning);
            Assert.Contains("scientific_name", preview.PharmacyColumns);

            var result = CatalogImportRunner.Apply(preview, sink, false, ApprovedProof(), LicNow);
            Assert.True(result.Applied);
            Assert.Equal(1, result.Created);
        }

        [Fact]
        public void A_Proof_Revoked_Between_Preview_And_Apply_Refuses_And_Writes_Nothing()
        {
            // The whole file waits: a refused apply writes nothing, the
            // grocery row included, and the same preview applies cleanly
            // once the proof holds again — the file is intact, not half
            // written.
            var sink = new RecordingSink();
            var preview = CatalogImportRunner.PreviewWithSink(
                File(",6221031234601,بنادول اكسترا,,مسكنات,pack,45.00,,60,,,,1",
                     ",6221031234567,طماطم,,خضروات,kg,12.50,,40,,,1"),
                sink, Licensed());
            Assert.Equal(2, preview.NewCount);

            var refused = CatalogImportRunner.Apply(preview, sink, false, RevokedProof(), LicNow);
            Assert.False(refused.Applied);
            Assert.Empty(sink.Created);
            Assert.Contains(refused.SkippedReasons, r => r.Contains("بنادول اكسترا"));

            var applied = CatalogImportRunner.Apply(preview, sink, false, ApprovedProof(), LicNow);
            Assert.True(applied.Applied);
            Assert.Equal(2, applied.Created);
        }

        [Fact]
        public void A_Category_Only_Medicine_Row_Follows_The_Proof()
        {
            // Category مضاد حيوي declares the medicine the generic name
            // hides; the gate reads the category with the same terms as
            // the names.
            var unlicensed = CatalogImportRunner.Preview(
                File(",6221031234604,مسكن عام,,مضاد حيوي,pack,45.00,,60,,,,1"), null, null);
            Assert.Equal(1, unlicensed.RejectedCount);
            Assert.Contains("مضاد حيوي", unlicensed.Rows[0].Reason);

            var licensed = CatalogImportRunner.PreviewWithSink(
                File(",6221031234604,مسكن عام,,مضاد حيوي,pack,45.00,,60,,,,1"),
                new RecordingSink(), Licensed());
            Assert.Equal(0, licensed.RejectedCount);
            Assert.Equal(1, licensed.NewCount);
            Assert.True(licensed.Rows[0].IsMedicine);
        }

        [Fact]
        public void Grocery_Rows_Are_Unaffected_By_Every_Proof_State()
        {
            var stale = ApprovedProof();
            stale.LastVerifiedAt = LicNow.AddHours(-25);
            var submitted = new PharmacyLicenseState
            {
                Status = "submitted", Approved = false, LastVerifiedAt = LicNow,
            };
            foreach (var state in new PharmacyLicenseState[]
                { null, submitted, RevokedProof(), stale, ApprovedProof() })
            {
                var sink = new RecordingSink();
                var preview = CatalogImportRunner.PreviewWithSink(
                    File(",6221031234567,طماطم,,خضروات,kg,12.50,,40,,,1"),
                    sink, WithProof(state));
                Assert.Equal(0, preview.RejectedCount);
                Assert.Equal(1, preview.NewCount);
                Assert.False(preview.Rows[0].IsMedicine);

                var result = CatalogImportRunner.Apply(preview, sink, false, state, LicNow);
                Assert.True(result.Applied);
                Assert.Equal(1, result.Created);
            }
        }

        [Fact]
        public void Rows_Told_Apart_Only_By_Discarded_Concentration_Need_A_Retained_Id()
        {
            // Two approved rows, one name, told apart only by a
            // concentration this catalogue cannot store: landing both
            // would keep two products nothing can tell apart on the next
            // import. A retained identifier (barcode/sku) keeps them
            // apart; a single row lands with the columns warning.
            var header = Header + ",scientific_name,form,concentration,pack_size,prescription";
            var pair = header + "\r\n"
                + ",,صنف,,مسكنات,piece,10.00,,5,,,,,Paracetamol,tablet,100mg,20,0\r\n"
                + ",,صنف,,مسكنات,piece,12.00,,5,,,,,Paracetamol,tablet,200mg,20,0\r\n";
            var preview = CatalogImportRunner.PreviewWithSink(pair, new RecordingSink(), Licensed());
            Assert.Equal(2, preview.RejectedCount);
            Assert.Equal(0, preview.NewCount);
            Assert.Contains("باركود", preview.Rows[0].Reason);

            var single = header + "\r\n"
                + ",,صنف,,مسكنات,piece,10.00,,5,,,,,Paracetamol,tablet,100mg,20,0\r\n";
            var one = CatalogImportRunner.PreviewWithSink(single, new RecordingSink(), Licensed());
            Assert.Equal(0, one.RejectedCount);
            Assert.Equal(1, one.NewCount);

            var identified = header + "\r\n"
                + ",6221031234610,صنف,,مسكنات,piece,10.00,,5,,,,,Paracetamol,tablet,100mg,20,0\r\n"
                + ",6221031234611,صنف,,مسكنات,piece,12.00,,5,,,,,Paracetamol,tablet,200mg,20,0\r\n";
            var both = CatalogImportRunner.PreviewWithSink(identified, new RecordingSink(), Licensed());
            Assert.Equal(0, both.RejectedCount);
            Assert.Equal(2, both.NewCount);
        }

        [Fact]
        public void A_Stale_Proof_Refuses_Medicine_With_The_Stale_Sentence()
        {
            var stale = ApprovedProof();
            stale.LastVerifiedAt = LicNow.AddHours(-25);
            var preview = CatalogImportRunner.PreviewWithSink(
                File(",6221031234601,بنادول اكسترا,,مسكنات,pack,45.00,,60,,,,1"),
                new RecordingSink(), WithProof(stale));
            Assert.Equal(1, preview.RejectedCount);
            Assert.Contains("24 ساعة", preview.Rows[0].Reason);
        }

        [Fact]
        public void A_Grocery_File_Is_Not_Touched_By_The_Pharmacy_Refusal()
        {
            var preview = CatalogImportRunner.Preview(
                File(",6221031234567,طماطم,,خضروات,kg,12.50,,40,,,1"), null, null);
            Assert.Equal(0, preview.RejectedCount);
            Assert.Equal(1, preview.NewCount);
            Assert.Empty(preview.PharmacyColumns);
        }
    }
}
