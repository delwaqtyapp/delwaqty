using System;
using System.Collections.Generic;
using System.Linq;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Import;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// Every refusal in the table, reached by an input that produces it and asserted by the exact
    /// sentence. A refusal nobody can trigger is either dead code or a path that quietly takes a
    /// different branch, and both are worth knowing before a shop hits them - so this test does not
    /// read the source, it runs the import.
    /// </summary>
    public class ImportRefusalReachabilityTests
    {
        private const string Header =
            "barcode,name_ar,name_en,category,unit,price,compare_at_price,stock,image,sku,available";

        private static string File(params string[] rows)
        {
            return Header + "\r\n" + string.Join("\r\n", rows) + "\r\n";
        }

        private static CatalogProductRecord Product(string id, string nameAr, string barcode, string sku = null)
        {
            return new CatalogProductRecord { Id = id, NameAr = nameAr, Barcode = barcode, Sku = sku, Price = 10m };
        }

        /// <summary>Run the import and return every sentence it said, refusals and warnings.</summary>
        private static List<string> Said(string csv, List<CatalogProductRecord> shop, ImportOptions options)
        {
            var said = new List<string>();
            try
            {
                var preview = CatalogImportRunner.Preview(csv, shop, options);
                foreach (var row in preview.Rows)
                {
                    said.AddRange(row.Reasons);
                    said.AddRange(row.Warnings);
                }
            }
            catch (CatalogImportFormatException ex)
            {
                said.Add(ex.Message);
            }
            return said;
        }

        private static void Expect(string name, string template, string csv,
            List<CatalogProductRecord> shop = null, ImportOptions options = null)
        {
            var said = Said(csv, shop, options);
            // The template with its holes filled by anything: match the Arabic skeleton around them.
            var parts = template.Split(new[] { "{0}", "{1}" }, StringSplitOptions.None)
                .Where(p => p.Trim().Length > 0).ToList();
            var reached = said.Any(s => parts.All(p => s.Contains(p)));
            Assert.True(reached,
                name + " was never said.\n  expected: " + template + "\n  said: " + string.Join(" | ", said));
        }

        [Fact]
        public void Every_Refusal_Can_Be_Reached_By_A_Real_Row() =>
            // The list is the table's, so a refusal added without an input to reach it fails here.
            Expect(ImportRefusals.PriceNotNumber, ImportRefusals.PriceNotNumber, File("6220001,طماطم,,خضروات,kg,abc,,,,,1"));

        [Fact]
        public void Price_Negative() =>
            Expect("PriceNegative", ImportRefusals.PriceNegative, File("6220001,طماطم,,خضروات,kg,-5,,,,,1"));

        [Fact]
        public void Compare_At_Not_A_Number() =>
            Expect("CompareAtNotNumber", ImportRefusals.CompareAtNotNumber,
                File("6220001,طماطم,,خضروات,kg,12.50,abc,40,,,1"));

        [Fact]
        public void Compare_At_Negative() =>
            Expect("CompareAtNegative", ImportRefusals.CompareAtNegative,
                File("6220001,طماطم,,خضروات,kg,12.50,-1,40,,,1"));

        [Fact]
        public void Stock_Not_A_Number() =>
            Expect("StockNotNumber", ImportRefusals.StockNotNumber, File("6220001,طماطم,,خضروات,kg,12.50,,many,,,1"));

        [Fact]
        public void Stock_Negative() =>
            Expect("StockNegative", ImportRefusals.StockNegative, File("6220001,طماطم,,خضروات,kg,12.50,,-3,,,1"));

        [Fact]
        public void Stock_Fractional_Needs_A_Weight_Or_A_Volume() =>
            Expect("StockFractionalNeedsWeight", ImportRefusals.StockFractionalNeedsWeight,
                File("6220001,طماطم,,خضروات,piece,12.50,,1.5,,,1"));

        [Fact]
        public void Available_Must_Be_One_Or_Zero() =>
            Expect("AvailableNotOneOrZero", ImportRefusals.AvailableNotOneOrZero,
                File("6220001,طماطم,,خضروات,kg,12.50,,40,,,maybe"));

        [Fact]
        public void Unknown_Unit() =>
            Expect("UnknownUnit", ImportRefusals.UnknownUnit, File("6220001,طماطم,,خضروات,box,12.50,,40,,,1"));

        [Fact]
        public void Barcode_Twice_In_The_File() =>
            Expect("BarcodeTwiceInFile", ImportRefusals.BarcodeTwiceInFile,
                File("6220001,طماطم,,خضروات,kg,12.50,,40,,,1", "6220001,بطاطس,,خضروات,kg,9.00,,40,,,1"));

        [Fact]
        public void Item_Id_Not_In_This_Shop() =>
            Expect("ItemIdNotInShop", ImportRefusals.ItemIdNotInShop,
                "item_id,barcode,name_ar,unit,price\r\nno-such-id,,طماطم,kg,12.50\r\n",
                new List<CatalogProductRecord> { Product("p1", "بطاطس", "6220002") });

        [Fact]
        public void Item_Id_And_Barcode_Disagree() =>
            Expect("ItemIdAndBarcodeDisagree", ImportRefusals.ItemIdAndBarcodeDisagree,
                "item_id,barcode,name_ar,unit,price\r\np1,6220002,طماطم,kg,12.50\r\n",
                new List<CatalogProductRecord> { Product("p1", "طماطم", "6220001"), Product("p2", "بطاطس", "6220002") });

        [Fact]
        public void Sku_Used_By_More_Than_One_Product() =>
            Expect("SkuUsedByMany", ImportRefusals.SkuUsedByMany,
                "barcode,name_ar,unit,price,sku\r\n,طماطم,kg,12.50,SKU-1\r\n",
                new List<CatalogProductRecord>
                {
                    Product("p1", "طماطم", "6220001", "SKU-1"),
                    Product("p2", "بطاطس", "6220002", "SKU-1"),
                });

        [Fact]
        public void Sku_Already_Taken() =>
            // The row names one product by barcode and carries the sku of another: the two keys
            // disagree about which product this is, and guessing is how stock lands on the wrong one.
            Expect("SkuTaken", ImportRefusals.SkuTaken,
                "barcode,name_ar,unit,price,sku\r\n6220002,طماطم تانية,kg,12.50,SKU-1\r\n",
                new List<CatalogProductRecord>
                {
                    Product("p1", "طماطم", "6220001", "SKU-1"),
                    Product("p2", "بطاطس", "6220002", "SKU-2"),
                });

        [Fact]
        public void Name_Matches_More_Than_One_Product() =>
            Expect("NameMatchesMany", ImportRefusals.NameMatchesMany,
                File(",طماطم,,خضروات,kg,12.50,,40,,,1"),
                new List<CatalogProductRecord>
                {
                    Product("p1", "طماطم", "6220001"),
                    Product("p2", "طماطم", "6220002"),
                });

        [Fact]
        public void Same_Product_Twice() =>
            Expect("SameProductTwice", ImportRefusals.SameProductTwice,
                File("6220001,طماطم,,خضروات,kg,12.50,,40,,,1", ",طماطم,,خضروات,kg,12.50,,40,,,1"));

        [Fact]
        public void New_Row_Needs_A_Name() =>
            Expect("NewNeedsName", ImportRefusals.NewNeedsName, File("6220001,,,,kg,12.50,,40,,,1"));

        [Fact]
        public void New_Row_Needs_A_Price() =>
            Expect("NewNeedsPrice", ImportRefusals.NewNeedsPrice, File("6220001,طماطم,,خضروات,kg,,,,,,1"));

        [Fact]
        public void Image_Link_Is_Not_Http() =>
            // The link lives in the file's own `image_url` column, not in `image`: a value in `image`
            // is a file name and is looked for in the folder, so it never reaches this check.
            Expect("ImageLinkNotHttp", ImportRefusals.ImageLinkNotHttp,
                "barcode,name_ar,unit,price,image_url\r\n6220001,طماطم,kg,12.50,ftp://x/y.jpg\r\n",
                null, new ImportOptions { ImageFiles = new List<string>() });

        [Fact]
        public void Image_Is_The_Wrong_Format() =>
            Expect("ImageWrongFormat", ImportRefusals.ImageWrongFormat,
                File("6220001,طماطم,,خضروات,kg,12.50,,40,pic.bmp,,1"),
                null, new ImportOptions { ImageFiles = new List<string> { "pic.bmp" } });

        [Fact]
        public void Image_Is_Not_In_The_Folder() =>
            Expect("ImageNotInFolder", ImportRefusals.ImageNotInFolder,
                File("6220001,طماطم,,خضروات,kg,12.50,,40,tomato.jpg,,1"),
                null, new ImportOptions { ImageFiles = new List<string> { "potato.jpg" } });

        [Fact]
        public void Picture_With_No_Folder_Given_Is_A_Warning() =>
            Expect("PictureNoFolderGiven", ImportRefusals.PictureNoFolderGiven,
                File("6220001,طماطم,,خضروات,kg,12.50,,40,tomato.jpg,,1"));

        [Fact]
        public void Empty_File() =>
            Expect("FileEmpty", ImportRefusals.FileEmpty, "");

        [Fact]
        public void File_Missing_A_Required_Column() =>
            Expect("FileMissingColumn", ImportRefusals.FileMissingColumn, "barcode,price\r\n6220001,12.50\r\n");

        [Fact]
        public void Every_Refusal_In_The_Table_Has_A_Reachability_Test()
        {
            // The guard on this file: a refusal added to the table without a test that reaches it
            // is the dead one. The list of tests is this class's own method names.
            var tested = typeof(ImportRefusalReachabilityTests)
                .GetMethods()
                .Select(m => m.Name)
                .ToList();
            var known = new Dictionary<string, string>
            {
                { ImportRefusals.PriceNotNumber, "Every_Refusal_Can_Be_Reached_By_A_Real_Row" },
                { ImportRefusals.PriceNegative, "Price_Negative" },
                { ImportRefusals.CompareAtNotNumber, "Compare_At_Not_A_Number" },
                { ImportRefusals.CompareAtNegative, "Compare_At_Negative" },
                { ImportRefusals.StockNotNumber, "Stock_Not_A_Number" },
                { ImportRefusals.StockNegative, "Stock_Negative" },
                { ImportRefusals.StockFractionalNeedsWeight, "Stock_Fractional_Needs_A_Weight_Or_A_Volume" },
                { ImportRefusals.AvailableNotOneOrZero, "Available_Must_Be_One_Or_Zero" },
                { ImportRefusals.UnknownUnit, "Unknown_Unit" },
                { ImportRefusals.BarcodeTwiceInFile, "Barcode_Twice_In_The_File" },
                { ImportRefusals.ItemIdNotInShop, "Item_Id_Not_In_This_Shop" },
                { ImportRefusals.ItemIdAndBarcodeDisagree, "Item_Id_And_Barcode_Disagree" },
                { ImportRefusals.SkuUsedByMany, "Sku_Used_By_More_Than_One_Product" },
                { ImportRefusals.SkuTaken, "Sku_Already_Taken" },
                { ImportRefusals.NameMatchesMany, "Name_Matches_More_Than_One_Product" },
                { ImportRefusals.SameProductTwice, "Same_Product_Twice" },
                { ImportRefusals.NewNeedsName, "New_Row_Needs_A_Name" },
                { ImportRefusals.NewNeedsPrice, "New_Row_Needs_A_Price" },
                { ImportRefusals.ImageLinkNotHttp, "Image_Link_Is_Not_Http" },
                { ImportRefusals.ImageWrongFormat, "Image_Is_The_Wrong_Format" },
                { ImportRefusals.ImageNotInFolder, "Image_Is_Not_In_The_Folder" },
                { ImportRefusals.PictureNoFolderGiven, "Picture_With_No_Folder_Given_Is_A_Warning" },
                { ImportRefusals.FileEmpty, "Empty_File" },
                { ImportRefusals.FileMissingColumn, "File_Missing_A_Required_Column" },
            };
            foreach (var template in ImportRefusals.All)
                Assert.True(known.ContainsKey(template), "a refusal has no reachability test: " + template);
            foreach (var kv in known)
                Assert.True(tested.Contains(kv.Value), "the reachability test is missing: " + kv.Value);
        }
    }
}
