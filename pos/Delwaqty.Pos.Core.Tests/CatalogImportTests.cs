using System;
using System.IO;
using System.Linq;
using System.Text;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Catalog.Import;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The catalogue import, from the merchant's side: one CSV, one preview, and the promise
    /// that the file a shop actually has - exported from Excel, Arabic names, a few rows he
    /// typed by hand - is read without him having to learn a format.
    /// </summary>
    public sealed class CatalogImportTests
    {
        private static CatalogImportPlan Validate(string csv)
        {
            return CatalogImportValidator.Validate(CatalogImportParser.ParseText(csv), new CatalogImportContext());
        }

        private static CatalogImportPlan Validate(string csv, CatalogImportContext context)
        {
            return CatalogImportValidator.Validate(CatalogImportParser.ParseText(csv), context);
        }

        private static CatalogImportContext Shop(params RetailProduct[] products)
        {
            var context = new CatalogImportContext();
            foreach (var product in products) context.Existing.Add(product);
            return context;
        }

        [Fact]
        public void The_header_survives_a_BOM_and_the_Arabic_comes_through()
        {
            // Excel writes a BOM on every file it saves, and a BOM inside the first header
            // name is the most common reason a correct file is rejected.
            var csv = "\uFEFFbarcode,name_ar,name_en,price\r\n6221031234567,طماطم,Tomato,12.50\r\n";
            var plan = Validate(csv);

            Assert.Null(plan.FileError);
            Assert.Equal(1, plan.NewCount);
            var row = plan.Rows[0];
            Assert.Equal("طماطم", row.NameAr);
            Assert.Equal("Tomato", row.NameEn);
            Assert.Equal(12.50m, row.Price.Value);
            Assert.Equal("6221031234567", row.Barcode);
        }

        [Fact]
        public void A_broken_row_in_the_middle_does_not_take_the_good_rows_with_it()
        {
            // The whole promise of the feature to a man with one spreadsheet: three broken
            // rows in the middle, and the good rows around them still import. Each broken row
            // comes back with a reason that names the value, because "rejected" alone is not
            // something he can act on.
            var csv =
                "barcode,name_ar,name_en,unit,price\r\n" +
                "6221000000001,سكر,Sugar,pack,26.00\r\n" +   // line 2: new
                "6221000000002,شاي,Tea,pack,abc\r\n" +       // line 3: price is not a number
                "6221000000003,لبن,Milk,kilo,18.00\r\n" +    // line 4: unit is not one of the five
                "6221000000004,,,pack,10.00\r\n" +           // line 5: no name_ar
                ",مياه,Water,piece,5.00\r\n" +               // line 6: no barcode - loose goods, valid
                "6221000000006,زيت,Oil,litre,64.00\r\n";     // line 7: new

            var plan = Validate(csv);

            Assert.Null(plan.FileError);
            Assert.Equal(6, plan.Rows.Count);
            Assert.Equal(new[] { 2, 6, 7 }, plan.NewRows.Select(r => r.Line).ToArray());
            Assert.Equal(new[] { 3, 4, 5 }, plan.RejectedRows.Select(r => r.Line).ToArray());
            Assert.Equal(0, plan.UpdateCount);
            Assert.True(plan.CanApply);

            var price = plan.RejectedRows[0];
            Assert.Equal(CatalogImportReason.PriceNotANumber, price.Reason);
            Assert.Contains("abc", price.ReasonText);

            var unit = plan.RejectedRows[1];
            Assert.Equal(CatalogImportReason.UnknownUnit, unit.Reason);
            Assert.Contains("kilo", unit.ReasonText);

            var name = plan.RejectedRows[2];
            Assert.Equal(CatalogImportReason.MissingNameAr, name.Reason);
            Assert.False(string.IsNullOrEmpty(name.ReasonText));

            // A row with no barcode is loose goods, not an error: the contract allows it and
            // the shop weighs them at the counter.
            Assert.Equal("مياه", plan.NewRows[1].NameAr);
            Assert.Null(plan.NewRows[1].Barcode);
        }

        [Fact]
        public void A_quoted_name_with_a_comma_does_not_shift_the_rest_of_the_row()
        {
            var csv = "barcode,name_ar,name_en,price\r\n6221,\"سكر, ناعم\",\"Sugar, fine\",26\r\n";
            var plan = Validate(csv);

            Assert.Null(plan.FileError);
            var row = plan.Rows[0];
            Assert.Equal("سكر, ناعم", row.NameAr);
            Assert.Equal("Sugar, fine", row.NameEn);
            Assert.Equal(26m, row.Price.Value);
        }

        [Fact]
        public void A_rejected_row_after_a_multiline_quoted_cell_still_reports_its_own_line()
        {
            // A quoted cell may hold a line break, so the line a merchant is told about has
            // to be the line the record starts on, not a count of physical lines.
            var csv = "barcode,name_ar,price\r\n" +
                      "6221,\"سكر\r\nناعم\",26\r\n" +
                      "6222,شاي,x\r\n";
            var plan = Validate(csv);

            Assert.Equal(2, plan.Rows.Count);
            Assert.Equal(2, plan.NewRows[0].Line);
            Assert.Contains("ناعم", plan.NewRows[0].NameAr);
            Assert.Equal(4, plan.RejectedRows[0].Line);
            Assert.Equal(CatalogImportReason.PriceNotANumber, plan.RejectedRows[0].Reason);
        }

        [Fact]
        public void The_second_row_with_the_same_barcode_is_rejected_and_names_the_first_line()
        {
            var csv = "barcode,name_ar,price\r\n6221,سكر,26\r\n6221,سكر تاني,27\r\n";
            var plan = Validate(csv);

            Assert.Equal(1, plan.NewCount);
            Assert.Equal(2, plan.NewRows[0].Line);
            var duplicate = plan.RejectedRows[0];
            Assert.Equal(3, duplicate.Line);
            Assert.Equal(CatalogImportReason.DuplicateBarcodeInFile, duplicate.Reason);
            Assert.Contains("2", duplicate.ReasonText);
        }

        [Fact]
        public void Arabic_digits_and_the_arabic_decimal_point_are_read_as_numbers()
        {
            // An Arabic keyboard produces ٢٦٫٥٠ and a barcode in Arabic-Indic digits. Both
            // are the same numbers the scanner and the shelf talk about.
            var csv = "barcode,name_ar,price,stock\r\n" +
                      "٦٢٢١٠٣١٢٣٤٥٦٧,سكر,٢٦٫٥٠,١٢\r\n";
            var plan = Validate(csv);

            Assert.Null(plan.FileError);
            var row = plan.Rows[0];
            Assert.Equal(CatalogImportState.New, row.State);
            Assert.Equal("6221031234567", row.Barcode);
            Assert.Equal(26.50m, row.Price.Value);
            Assert.Equal(12m, row.Stock.Value);
        }

        [Fact]
        public void A_comma_in_a_price_is_refused_rather_than_read_as_a_decimal_point()
        {
            // "1,200" read as 1.2 is a thousand-fold price error on a shelf, so the comma is
            // never a separator here - the merchant is told to write the dot.
            var csv = "barcode,name_ar,price\r\n6221,سكر,\"1,200\"\r\n";
            var plan = Validate(csv);

            var row = plan.Rows[0];
            Assert.Equal(CatalogImportReason.PriceNotANumber, row.Reason);
            Assert.Contains("1,200", row.ReasonText);
        }

        [Fact]
        public void A_blank_price_leaves_an_existing_price_alone_and_is_required_on_a_new_product()
        {
            // A blank cell never blanks a value: an empty price on a product the shop already
            // has leaves the price alone. On a product it does not have, there is nothing to
            // keep and a product that imports at zero is sold at zero.
            var context = Shop(new RetailProduct { Id = "p1", Barcode = "6221", NameAr = "سكر", Price = 26m });
            var existing = Validate("barcode,name_ar,price\r\n6221,سكر,\r\n", context);
            Assert.Equal(CatalogImportState.Update, existing.Rows[0].State);
            Assert.Null(existing.Rows[0].Price);
            Assert.Equal("p1", existing.Rows[0].Existing.Id);

            var fresh = Validate("barcode,name_ar,price\r\n6229,جديد,\r\n");
            Assert.Equal(CatalogImportReason.PriceRequired, fresh.Rows[0].Reason);
        }

        [Fact]
        public void With_no_barcode_a_row_matches_its_product_by_name_through_the_arabic_variants()
        {
            // A butcher's file has no barcodes at all. The name the shop typed as أرز and the
            // one in the file as ارز are the same product, so the row updates rather than
            // creating a second one.
            var context = Shop(new RetailProduct { Id = "p2", NameAr = "أرز", Price = 28m });
            var plan = Validate("barcode,name_ar,price\r\n,ارز,\r\n", context);

            Assert.Equal(CatalogImportState.Update, plan.Rows[0].State);
            Assert.Equal("p2", plan.Rows[0].Existing.Id);
        }

        [Fact]
        public void A_picture_named_but_absent_from_the_folder_is_rejected()
        {
            var csv = "barcode,name_ar,price,image\r\n6221,طماطم,12.50,tomato.jpg\r\n";

            var missing = Validate(csv);
            Assert.Equal(CatalogImportReason.ImageNotFound, missing.Rows[0].Reason);
            Assert.Contains("tomato.jpg", missing.Rows[0].ReasonText);

            var context = new CatalogImportContext();
            context.ImageFileNames.Add("TOMATO.JPG");   // Windows names files without case
            var found = Validate(csv, context);
            Assert.Equal(CatalogImportState.New, found.Rows[0].State);
        }

        [Fact]
        public void A_barcode_that_belongs_to_another_shop_is_rejected()
        {
            var context = new CatalogImportContext();
            context.BarcodesOtherShops.Add("6221031234567");
            var plan = Validate("barcode,name_ar,price\r\n6221031234567,طماطم,12.50\r\n", context);

            Assert.Equal(CatalogImportReason.BarcodeOtherShop, plan.Rows[0].Reason);
        }

        [Fact]
        public void A_row_with_more_cells_than_the_header_is_rejected_and_a_short_row_is_blank_filled()
        {
            var wide = Validate("barcode,name_ar,price\r\n6221,سكر,26,extra\r\n");
            Assert.Equal(CatalogImportReason.TooManyFields, wide.Rows[0].Reason);

            // Excel drops trailing empty cells, so a row that stops short is a row whose last
            // values are empty - not a broken row.
            var shortRow = Validate("barcode,name_ar,price,stock\r\n6221,سكر,26\r\n");
            Assert.Equal(CatalogImportState.New, shortRow.Rows[0].State);
            Assert.Null(shortRow.Rows[0].Stock);
        }

        [Fact]
        public void A_file_that_cannot_be_read_says_which_file_it_is()
        {
            var semicolons = Validate("barcode;name_ar;price\r\n6221;سكر;26\r\n");
            Assert.NotNull(semicolons.FileError);
            Assert.Contains(";", semicolons.FileError);
            Assert.False(semicolons.CanApply);

            var utf16 = CatalogImportParser.Parse(Encoding.Unicode.GetBytes("barcode,name_ar,price\r\n6221,سكر,26\r\n"));
            Assert.NotNull(utf16.FileError);

            var empty = Validate("");
            Assert.NotNull(empty.FileError);

            var noHeader = Validate("barcode,name,price\r\n6221,سكر,26\r\n");
            Assert.NotNull(noHeader.FileError);
            Assert.Contains("name_ar", noHeader.FileError);
        }

        [Fact]
        public void An_extra_column_the_contract_does_not_define_is_reported_and_not_rejected()
        {
            // A wholesaler's export carries columns we never heard of. The file still imports;
            // the preview is what tells the merchant those columns were not used.
            var plan = Validate("barcode,name_ar,price,supplier_cost\r\n6221,سكر,26,19.40\r\n");

            Assert.Null(plan.FileError);
            Assert.Equal(CatalogImportState.New, plan.Rows[0].State);
            Assert.Equal(new[] { "supplier_cost" }, plan.IgnoredColumns.ToArray());
        }

        [Fact]
        public void A_fraction_on_a_counted_unit_is_rejected_and_kept_on_a_weight()
        {
            // The shop counted that number, so half a piece is not rounded away silently.
            var csv = "barcode,name_ar,unit,price,stock\r\n" +
                      "6221,لحم,kg,340,0.75\r\n" +
                      "6222,سكر,pack,26,0.5\r\n";
            var plan = Validate(csv);

            Assert.Equal(0.75m, plan.Rows[0].Stock.Value);
            Assert.Equal(CatalogImportState.New, plan.Rows[0].State);
            Assert.Equal(CatalogImportReason.StockFractionalForCount, plan.Rows[1].Reason);
        }

        [Fact]
        public void The_pharmacy_columns_ride_the_same_runner()
        {
            // Pharmacy is the same importer with five more columns, stored cashier-side until
            // the server has somewhere to put them. There is no second code path to test.
            var csv = "barcode,name_ar,price,scientific_name,form,concentration,pack_size,prescription\r\n" +
                      "6221,بانادول,45.00,Paracetamol,tablet,500mg,24 tablets,1\r\n" +
                      "6222,كونجستال,35.00,,tablet,,20 tablets,x\r\n";
            var plan = Validate(csv);

            var row = plan.Rows[0];
            Assert.Equal(CatalogImportState.New, row.State);
            Assert.Equal("Paracetamol", row.ScientificName);
            Assert.Equal("tablet", row.Form);
            Assert.Equal("500mg", row.Concentration);
            Assert.Equal("24 tablets", row.PackSize);
            Assert.True(row.Prescription == true);

            Assert.Equal(CatalogImportReason.PrescriptionNotAFlag, plan.Rows[1].Reason);
        }

        [Fact]
        public void A_blank_available_leaves_the_flag_alone_and_a_zero_stops_the_product()
        {
            var context = Shop(new RetailProduct { Id = "p1", Barcode = "6221", NameAr = "سكر", Price = 26m });

            var blank = Validate("barcode,name_ar,price,available\r\n6221,سكر,,\r\n", context);
            Assert.Equal(CatalogImportState.Update, blank.Rows[0].State);
            Assert.False(blank.Rows[0].AvailableGiven);

            var stopped = Validate("barcode,name_ar,price,available\r\n6221,سكر,,0\r\n", context);
            Assert.True(stopped.Rows[0].AvailableGiven);
            Assert.False(stopped.Rows[0].Available);
        }

        [Theory]
        [InlineData("grocery.csv")]
        [InlineData("meat.csv")]
        [InlineData("household.csv")]
        [InlineData("pharmacy.csv")]
        public void Every_shipped_template_imports_without_a_rejection(string name)
        {
            // The templates are the first file a merchant sees, so they are the one file that
            // must import cleanly. The pictures they name are not in the repo - a shop's are -
            // so this test declares every picture the file names as present, which keeps the
            // test about the columns and the numbers rather than about sample images.
            var root = RepoRoot();
            Assert.True(root != null, "no pos/docs/templates above " + Directory.GetCurrentDirectory());
            var path = Path.Combine(root, "pos", "docs", "templates", name);
            var file = CatalogImportParser.Parse(File.ReadAllBytes(path));
            Assert.Null(file.FileError);

            var context = new CatalogImportContext();
            foreach (var record in file.Records)
            {
                var image = CatalogImportText.Trim(file.Cell(record, "image"));
                if (image != null) context.ImageFileNames.Add(image);
            }

            var plan = CatalogImportValidator.Validate(file, context);
            Assert.Equal(0, plan.RejectedCount);
            Assert.Equal(5, plan.NewCount);
        }

        private static string RepoRoot()
        {
            var dir = new DirectoryInfo(Directory.GetCurrentDirectory());
            for (var i = 0; i < 10 && dir != null; i++)
            {
                if (Directory.Exists(Path.Combine(dir.FullName, "pos", "docs", "templates"))) return dir.FullName;
                dir = dir.Parent;
            }
            return null;
        }
    }
}
