using System;
using Delwaqty.Pos.Core.Sales;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class ReceiptTests
    {
        private static ReceiptBuilder.Context Ctx()
        {
            return new ReceiptBuilder.Context
            {
                StoreName = "ماركت الشفاء",
                StorePhone = "0123456789",
                StoreAddress = "ميت غمر - دقهلية",
                SaleId = "ab12",
                When = new DateTimeOffset(2026, 11, 23, 10, 30, 0, TimeSpan.Zero),
            };
        }

        [Fact]
        public void Receipt_Prints_A_Weight_At_The_Precision_It_Was_Priced_At()
        {
            // 0.333 kg at 340.55 is priced as 113.40. Printing "0.33" beside that total
            // makes the receipt disagree with itself: 0.33 x 340.55 is 112.38.
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "لحم بقري", Qty = 0.333m, UnitPrice = 340.55m, Unit = "kg" });
            s.AddPayment("cash", 113.40m);
            s.Close();

            var text = ReceiptBuilder.Build(Ctx(), s);

            // The item's OWN row, not any row: asserting that "113.4" appears somewhere let
            // this pass while the item row printed "11", because the subtotal and total rows
            // also carry the amount. The name line carries the unit, so the quantity column
            // holds the number and the row stays inside the width.
            // AppendLine writes Environment.NewLine, which is CRLF on the Windows runner: split
            // on the newline only and every line keeps a trailing carriage return, which makes a
            // width check off by one for a reason that has nothing to do with the receipt.
            var lines = text.Replace("\r\n", "\n").Split('\n');
            var nameLine = Array.FindIndex(lines, x => x.Contains("لحم بقري"));
            Assert.True(nameLine >= 0, "the item name line is missing");
            Assert.Contains("كجم", lines[nameLine]);
            Assert.Contains("0.333", lines[nameLine + 1]);
            Assert.Contains("340.55", lines[nameLine + 1]);
            Assert.Contains("113.4", lines[nameLine + 1]);
            // The row is ASCII only, so its length is its width: 3 spaces + Width, and a
            // row that grew past that had its amount trimmed off the end.
            Assert.True(lines[nameLine + 1].Length <= ReceiptBuilder.Width + 3,
                "the item row grew past the receipt width: '" + lines[nameLine + 1] + "'");
        }

        [Fact]
        public void Receipt_Shows_Lines_Totals_And_Payments()
        {
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "أرز مصري 5 كيلو", Qty = 2, UnitPrice = 45.5m });
            s.AddLine(new SaleLine { Name = "سكر", Qty = 1, UnitPrice = 30 });
            s.AddPayment("cash", 60);
            s.AddPayment("instapay", 61);
            s.Close();
            var text = ReceiptBuilder.Build(Ctx(), s);
            Assert.Contains("ماركت الشفاء", text);
            Assert.Contains("أرز مصري 5 كيلو", text);
            Assert.Contains("121", text);   // total
            Assert.Contains("نقدي", text);
            Assert.Contains("انستاباي", text);
            Assert.Contains("شكراً", text);
        }

        [Fact]
        public void Receipt_Names_A_Rejected_Transfer_Reference()
        {
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "زيت", Qty = 1, UnitPrice = 100 });
            s.AddPayment("instapay", 100);
            s.NoteDroppedTransferRef("instapay", "XYZ99");
            s.Close();
            var text = ReceiptBuilder.Build(Ctx(), s);
            Assert.Contains("غير مألوف", text);
            Assert.Contains("XYZ99", text);
        }

        [Fact]
        public void Deferred_Receipt_Names_The_Customer_And_The_Remainder()
        {
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "زيت", Qty = 1, UnitPrice = 100 });
            s.AddPayment("cash", 40);
            s.CustomerId = Guid.NewGuid().ToString();
            var ctx = Ctx();
            ctx.CustomerName = "الحاج محمود";
            s.Close();
            var text = ReceiptBuilder.Build(ctx, s);
            Assert.Contains("الحاج محمود", text);
            Assert.Contains("متبقي آجل", text);
            Assert.Contains("60", text);
        }

        [Fact]
        public void Method_Labels_Cover_The_Server_Set()
        {
            foreach (var m in SaleBuilder.AllowedMethods)
                Assert.False(string.IsNullOrWhiteSpace(ReceiptBuilder.MethodLabel(m)));
            Assert.Equal("فودافون كاش", ReceiptBuilder.MethodLabel("vodafone_cash"));
        }
    }
}
