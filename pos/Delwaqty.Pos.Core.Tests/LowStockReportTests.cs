using System.Collections.Generic;
using System.Linq;
using Delwaqty.Pos.Core.Catalog;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class LowStockReportTests
    {
        private static RetailProduct P(string id, string nameAr, decimal? stock, bool available = true)
        {
            return new RetailProduct { Id = id, NameAr = nameAr, Name = id, Price = 10, Stock = stock, Available = available };
        }

        [Fact]
        public void Out_Of_Stock_First_Then_Lowest()
        {
            var rows = LowStockReport.Build(new[]
            {
                P("a", "سكر", 3), P("b", "زيت", 0), P("c", "أرز", 5), P("d", "شاي", 50),
            }, threshold: 5);
            Assert.Equal(new[] { "b", "a", "c" }, rows.Select(r => r.Product.Id).ToArray());
            Assert.True(rows[0].IsOut);
            Assert.False(rows[1].IsOut);
        }

        [Fact]
        public void Untracked_And_Unavailable_Never_Appear()
        {
            var rows = LowStockReport.Build(new[]
            {
                P("untracked", "صنف بلا عد", null),
                P("hidden", "صنف مخفي", 0, available: false),
                P("low", "صنف ناقص", 1),
            }, threshold: 5);
            Assert.Equal(new[] { "low" }, rows.Select(r => r.Product.Id).ToArray());
        }

        [Fact]
        public void Threshold_Is_Inclusive_And_Suggestion_Refills_To_Double()
        {
            var rows = LowStockReport.Build(new[] { P("a", "سكر", 5), P("b", "زيت", 6) }, threshold: 5);
            Assert.Single(rows);
            Assert.Equal(5m, rows[0].SuggestedQty);
        }

        [Fact]
        public void Negative_Stock_Is_Out_And_Suggestion_Covers_The_Hole()
        {
            var rows = LowStockReport.Build(new[] { P("a", "سكر", -2) }, threshold: 5);
            Assert.True(rows[0].IsOut);
            Assert.Equal(12m, rows[0].SuggestedQty);
        }

        [Fact]
        public void Supplier_Text_Names_Qty_And_State()
        {
            var rows = LowStockReport.Build(new[]
            {
                P("a", "زيت طعام", 0), P("b", "سكر", 2),
            }, threshold: 5);
            var text = LowStockReport.ToSupplierText(rows, "محل النور", "2026-12-11");
            Assert.Contains("طلب بضاعة — محل النور — 2026-12-11", text);
            Assert.Contains("1. زيت طعام — المطلوب: 10 (نافد)", text);
            Assert.Contains("2. سكر — المطلوب: 8 (المتبقي: 2)", text);
        }

        [Fact]
        public void Empty_List_Says_So_In_Words()
        {
            var text = LowStockReport.ToSupplierText(new List<LowStockReport.Row>(), null, null);
            Assert.Contains("لا توجد نواقص", text);
        }

        [Theory]
        [InlineData("2,5")]   // comma: refused, never read as 25
        [InlineData("12,5")]  // comma: refused, never read as 125
        [InlineData("abc")]
        [InlineData("")]
        [InlineData("   ")]
        [InlineData("-1")]
        [InlineData("40000000000000000000000000000")]  // readable decimal, past the cap: refused, never an OverflowException in Build
        [InlineData("1000001")]  // one past MaxThreshold
        [InlineData(null)]
        public void Threshold_Unreadable_Is_Refused_Not_Defaulted(string text)
        {
            decimal v;
            Assert.False(LowStockReport.TryParseThreshold(text, out v));
        }

        [Theory]
        [InlineData("2.5", 2.5)]
        [InlineData("12.5", 12.5)]
        [InlineData("5", 5)]
        [InlineData("0", 0)]
        [InlineData(" 3 ", 3)]
        [InlineData("1000000", 1000000)]  // exactly MaxThreshold: still accepted
        public void Threshold_Reads_A_Decimal_Point(string text, double expected)
        {
            decimal v;
            Assert.True(LowStockReport.TryParseThreshold(text, out v));
            Assert.Equal((decimal)expected, v);
        }

        [Fact]
        public void Zero_Threshold_Never_Suggests_Ordering_Zero()
        {
            var rows = LowStockReport.Build(new[] { P("a", "زيت", 0) }, threshold: 0);
            Assert.Single(rows);
            Assert.True(rows[0].SuggestedQty > 0m);
            var text = LowStockReport.ToSupplierText(rows, null, null);
            Assert.DoesNotContain("المطلوب: 0", text);
        }

        [Fact]
        public void Build_With_Huge_Threshold_Does_Not_Throw()
        {
            // Direct caller bypassing TryParseThreshold: capped, not OverflowException.
            var rows = LowStockReport.Build(new[] { P("a", "زيت", 0) },
                threshold: 40000000000000000000000000000m);
            Assert.Single(rows);
            Assert.Equal(2000000m, rows[0].SuggestedQty);
        }

        [Fact]
        public void The_Untracked_Count_Is_The_Number_The_Board_Left_Out()
        {
            // Three products the list cannot speak for: one imported with a blank stock cell, one
            // published with no count, one of those hidden. Only the two the shop is actually
            // offering are counted - a hidden product is a different sentence.
            var products = new[]
            {
                new RetailProduct { Id = "a", Name = "Rice", Price = 10m, Stock = null, Available = true },
                new RetailProduct { Id = "b", Name = "Sugar", Price = 10m, Stock = null, Available = true },
                new RetailProduct { Id = "c", Name = "Tea", Price = 10m, Stock = null, Available = false },
                new RetailProduct { Id = "d", Name = "Bread", Price = 10m, Stock = 2m, Available = true },
            };
            Assert.Equal(2, LowStockReport.UntrackedCount(products));
            Assert.Equal(0, LowStockReport.UntrackedCount(null));
            // And the two it counts are exactly the products the board drops while the shop is still
            // offering them. The board drops three of these four - a and b untracked, c hidden - so the
            // difference that matters is not "what the board left out" but "what it left out and the
            // shop still sells": that set is a and b, and it is what the number names.
            var rows = LowStockReport.Build(products, 5m);
            var shown = new List<string>();
            foreach (var r in rows) shown.Add(r.Product.Id);
            var droppedButOffered = new List<string>();
            foreach (var p in products)
                if (!shown.Contains(p.Id) && p.Available) droppedButOffered.Add(p.Id);
            droppedButOffered.Sort(System.StringComparer.Ordinal);
            Assert.Equal("a,b", string.Join(",", droppedButOffered));
            // The hidden one is absent for its own reason and is not part of that set.
            Assert.DoesNotContain("c", droppedButOffered);
        }

        [Fact]
        public void Null_Inputs_Do_Not_Throw()
        {
            Assert.Empty(LowStockReport.Build(null, 5));
            Assert.Contains("لا توجد نواقص", LowStockReport.ToSupplierText(null, null, null));
        }
    }
}
