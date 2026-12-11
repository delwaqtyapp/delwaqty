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

        [Fact]
        public void Null_Inputs_Do_Not_Throw()
        {
            Assert.Empty(LowStockReport.Build(null, 5));
            Assert.Contains("لا توجد نواقص", LowStockReport.ToSupplierText(null, null, null));
        }
    }
}
