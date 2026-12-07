using System;
using System.Collections.Generic;
using System.Linq;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Catalog.Import;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The preview is what a merchant actually reads before he presses apply, so these tests
    /// are about what he sees: old value to new value, a blank cell that changes nothing, and
    /// a column the till cannot store that is named instead of vanishing.
    /// </summary>
    public sealed class CatalogImportPreviewTests
    {
        private static CatalogImportPreview Preview(string csv, CatalogImportContext context)
        {
            var plan = CatalogImportValidator.Validate(CatalogImportParser.ParseText(csv), context);
            return CatalogImportPreview.Build(plan, null);
        }

        private static CatalogImportContext Shop(params RetailProduct[] products)
        {
            var context = new CatalogImportContext();
            foreach (var product in products) context.Existing.Add(product);
            return context;
        }

        [Fact]
        public void A_price_change_reads_as_old_to_new()
        {
            var context = Shop(new RetailProduct { Id = "p1", Barcode = "6221", NameAr = "سكر", Price = 26m });
            var preview = Preview("barcode,name_ar,price\r\n6221,سكر,28.50\r\n", context);

            Assert.Equal(1, preview.UpdateCount);
            var row = preview.Rows[0];
            Assert.Equal(1, row.Changes.Count);
            Assert.Equal("price", row.Changes[0].Column);
            Assert.Equal("26.00", row.Changes[0].Old);
            Assert.Equal("28.50", row.Changes[0].New);
            Assert.Contains("سطر 2", row.Summary);
        }

        [Fact]
        public void A_blank_price_is_not_a_change_and_the_row_says_so()
        {
            // The contract's rule, as the merchant sees it: an empty price cell leaves the
            // price alone, so the preview shows no change at all rather than 0.00.
            var context = Shop(new RetailProduct { Id = "p1", Barcode = "6221", NameAr = "سكر", Price = 26m });
            var preview = Preview("barcode,name_ar,price\r\n6221,سكر,\r\n", context);

            Assert.Equal(0, preview.UpdateCount);
            Assert.Equal(1, preview.UnchangedCount);
            Assert.False(preview.Rows[0].HasChanges);
            Assert.Contains("مفيش تغيير", preview.Rows[0].Summary);
        }

        [Fact]
        public void A_new_product_shows_what_it_will_create_with_nothing_to_compare()
        {
            var preview = Preview("barcode,name_ar,name_en,price\r\n6221,طماطم,Tomato,12.50\r\n", new CatalogImportContext());

            Assert.Equal(1, preview.NewCount);
            var row = preview.Rows[0];
            var price = row.Changes.First(c => c.Column == "price");
            Assert.Null(price.Old);
            Assert.Equal("12.50", price.New);
            var name = row.Changes.First(c => c.Column == "name_en");
            Assert.Equal("Tomato", name.New);
            Assert.Contains("صنف جديد", row.Summary);
        }

        [Fact]
        public void A_rejected_row_carries_its_reason_and_no_changes()
        {
            var preview = Preview("barcode,name_ar,price\r\n6221,سكر,26\r\n6222,شاي,abc\r\n", new CatalogImportContext());

            Assert.Equal(1, preview.RejectedCount);
            var rejected = preview.Rows[1];
            Assert.False(rejected.HasChanges);
            Assert.Contains("سطر 3", rejected.Summary);
            Assert.Contains("abc", rejected.Summary);
        }

        [Fact]
        public void A_column_the_till_cannot_store_is_reported_and_not_dropped()
        {
            // The mechanism, with a till that cannot store a category: the value is named in
            // the preview rather than dropped. Today every contract column is stored, so the
            // set is passed in explicitly - the day a column arrives that the cashier has
            // nowhere to put, this is the line that reports it.
            var plan = CatalogImportValidator.Validate(
                CatalogImportParser.ParseText("barcode,name_ar,price,category\r\n6221,سكر,26,بقالة\r\n"),
                new CatalogImportContext());
            var stored = CatalogImportPreview.StoredByLocalModel();
            stored.Remove("category");

            var preview = CatalogImportPreview.Build(plan, stored);

            var row = preview.Rows[0];
            Assert.DoesNotContain(row.Changes, c => c.Column == "category");
            Assert.Contains("التصنيف (category)", row.NotStored);
            Assert.Contains("التصنيف (category)", preview.NotStoredColumns);
        }

        [Fact]
        public void Nothing_the_contract_defines_is_left_over_with_the_local_extension()
        {
            // The other half of the same rule: with the extended local table, a full pharmacy
            // row has nothing read-but-not-stored. If this ever fails, a column the contract
            // defines has stopped being stored and the preview is the only place that says so.
            var csv = "barcode,name_ar,name_en,category,unit,price,compare_at_price,stock,image,image_url,sku,available," +
                      "scientific_name,form,concentration,pack_size,prescription\r\n" +
                      "6221,بانادول,Panadol,مسكنات,pack,45.00,50.00,60,panadol.jpg,https://example.test/p.jpg,SKU-9,1," +
                      "Paracetamol,tablet,500mg,24 tablets,1\r\n";
            var context = new CatalogImportContext();
            context.ImageFileNames.Add("panadol.jpg");
            var preview = Preview(csv, context);

            Assert.Empty(preview.NotStoredColumns);
            Assert.Empty(preview.Rows[0].NotStored);
            Assert.Contains(preview.Rows[0].Changes, c => c.Column == "scientific_name");
        }

        [Fact]
        public void Storing_more_columns_turns_them_into_changes_with_no_other_edit()
        {
            // The same file and the same code: once the applier can store a category, the
            // preview reports it as a change and stops calling it unstored.
            var plan = CatalogImportValidator.Validate(
                CatalogImportParser.ParseText("barcode,name_ar,price,category\r\n6221,سكر,26,بقالة\r\n"),
                new CatalogImportContext());
            var stored = CatalogImportPreview.StoredByLocalModel();
            stored.Add("category");

            var preview = CatalogImportPreview.Build(plan, stored);

            var row = preview.Rows[0];
            Assert.Contains(row.Changes, c => c.Column == "category" && c.New == "بقالة");
            Assert.Empty(row.NotStored);
            Assert.Empty(preview.NotStoredColumns);
        }

        [Fact]
        public void A_unit_change_is_shown_in_the_word_the_receipt_uses()
        {
            var context = Shop(new RetailProduct { Id = "p1", Barcode = "6221", NameAr = "لحم", Price = 340m, Unit = "kg" });
            var preview = Preview("barcode,name_ar,unit,price\r\n6221,لحم,piece,\r\n", context);

            var unit = preview.Rows[0].Changes.First(c => c.Column == "unit");
            Assert.Equal("كجم", unit.Old);
            Assert.Equal("قطعة", unit.New);
        }

        [Fact]
        public void The_counts_add_up_to_the_rows()
        {
            var context = Shop(
                new RetailProduct { Id = "p1", Barcode = "6221", NameAr = "سكر", Price = 26m },
                new RetailProduct { Id = "p2", Barcode = "6222", NameAr = "شاي", Price = 40m });
            var csv = "barcode,name_ar,price\r\n" +
                      "6221,سكر,28\r\n" +        // update
                      "6222,شاي,40\r\n" +        // exists, nothing changes
                      "6223,زيت,64\r\n" +        // new
                      "6224,لبن,x\r\n" +         // rejected
                      "6225,مياه,5\r\n";         // new
            var preview = Preview(csv, context);

            Assert.Equal(2, preview.NewCount);
            Assert.Equal(1, preview.UpdateCount);
            Assert.Equal(1, preview.UnchangedCount);
            Assert.Equal(1, preview.RejectedCount);
            Assert.Equal(preview.Rows.Count,
                preview.NewCount + preview.UpdateCount + preview.UnchangedCount + preview.RejectedCount);
            Assert.True(preview.CanApply);
        }
    }
}
