using System;
using System.Linq;
using Delwaqty.Pos.Core.Catalog;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The line that explains the products the reorder board cannot show.
    ///
    /// products.stock_quantity NULL means untracked - 1239 gives that switch to the merchant -
    /// and an import with a blank count on a new row writes exactly that (never zero). The board
    /// lists tracked products only, so an imported uncounted product used to be in the catalogue
    /// and absent from the board with nothing anywhere saying why. These pin the count and the
    /// sentence, including the two ways it could lie: calling a tracked zero untracked, and
    /// reading as an error rather than a choice.
    /// </summary>
    public class UntrackedStockBoardTests
    {
        private static RetailProduct P(string id, string nameAr, decimal? stock, bool available = true)
        {
            return new RetailProduct { Id = id, Name = id, NameAr = nameAr, Price = 10m, Stock = stock, Available = available };
        }

        [Fact]
        public void Only_A_Product_With_No_Count_Is_Untracked()
        {
            var u = LowStockReport.UntrackedProducts(new[]
            {
                P("a", "أرز", null),
                P("b", "سكر", 0m),
                P("c", "زيت", 5m),
            });

            Assert.Equal(1, u.Count);
            Assert.Equal("a", u.Products[0].Id);
        }

        [Fact]
        public void A_Tracked_Zero_Is_Not_Untracked()
        {
            // The confusion that matters: a product counted at zero is out of stock and belongs
            // on the reorder list. A product nobody counted is a different thing entirely, and
            // telling the merchant it is "not tracking stock" when he counted zero would be
            // worse than silence.
            var u = LowStockReport.UntrackedProducts(new[] { P("b", "سكر", 0m) });
            Assert.Equal(0, u.Count);
            Assert.Null(u.Sentence);
        }

        [Fact]
        public void The_Line_Says_It_Is_A_Choice_And_Where_To_Change_It()
        {
            var u = LowStockReport.UntrackedProducts(new[] { P("a", "أرز", null), P("b", "سكر", null) });

            Assert.Contains("اختيار مش خطأ", u.Sentence);
            Assert.Contains("شاشة الأصناف", u.Sentence);
            Assert.Contains("2", u.Sentence);
        }

        [Fact]
        public void One_Product_Reads_As_One_Product_Not_As_The_Number_One()
        {
            var u = LowStockReport.UntrackedProducts(new[] { P("a", "أرز", null) });
            Assert.Contains("صنف واحد", u.Sentence);
            Assert.DoesNotContain("1 صنف", u.Sentence);
        }

        [Fact]
        public void No_Untracked_Products_Means_No_Line_At_All()
        {
            var u = LowStockReport.UntrackedProducts(new[] { P("a", "أرز", 3m) });
            Assert.Equal(0, u.Count);
            Assert.Null(u.Sentence);
        }

        [Fact]
        public void A_Hidden_Product_That_Was_Never_Counted_Is_Still_Counted_Here()
        {
            // It is hidden AND untracked; the line speaks about the count, which is the fact
            // this line owns. Hiding is a different reason a product is missing from the board.
            var u = LowStockReport.UntrackedProducts(new[] { P("a", "أرز", null, available: false) });
            Assert.Equal(1, u.Count);
        }

        [Fact]
        public void The_List_Is_Sorted_By_Display_Name()
        {
            var u = LowStockReport.UntrackedProducts(new[]
            {
                P("c", "زيت", null),
                P("a", "أرز", null),
                P("b", "تمر", null),
            });
            Assert.Equal(new[] { "أرز", "تمر", "زيت" }, u.Products.Select(p => p.NameAr).ToArray());
        }

        [Fact]
        public void Null_Input_Does_Not_Throw()
        {
            var u = LowStockReport.UntrackedProducts(null);
            Assert.Equal(0, u.Count);
            Assert.Null(u.Sentence);
        }

        [Fact]
        public void Null_Entries_In_The_Catalogue_Are_Skipped()
        {
            var u = LowStockReport.UntrackedProducts(new RetailProduct[] { null, P("a", "أرز", null) });
            Assert.Equal(1, u.Count);
        }
    }
}
