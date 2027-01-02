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
        public void A_Weight_Line_Prints_Its_Unit_And_A_Counted_Line_Does_Not()
        {
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "لحمة بقري", Qty = 0.75m, UnitPrice = 340m, IsWeightBased = true, Unit = "kg" });
            s.AddLine(new SaleLine { Name = "خبز بلدي", Qty = 2, UnitPrice = 6m });
            s.AddPayment("cash", s.Total);
            s.Close();
            var text = ReceiptBuilder.Build(Ctx(), s);

            // The weight line: 0.75 كجم × 340 = 255, and the unit is on the slip because "0.75"
            // alone reads as three quarters of a piece to the customer holding it.
            Assert.Contains("0.75 كجم", text);
            Assert.Contains("255", text);

            // The counted line keeps the shape it always had: a bare number, no label. This is the
            // regression the change could have caused - a receipt that labels every line is a
            // receipt a merchant has to re-learn at the counter.
            var lines = text.Split('\n');
            for (int i = 0; i < lines.Length; i++)
            {
                if (lines[i].Contains("خبز بلدي") && i + 1 < lines.Length)
                {
                    Assert.DoesNotContain("كجم", lines[i + 1]);
                    Assert.Contains("12", lines[i + 1]);   // 2 x 6, the line total
                    break;
                }
            }
            // And exactly one line carries the label.
            Assert.Equal(1, text.Split(new[] { "كجم" }, StringSplitOptions.None).Length - 1);
        }

        [Fact]
        public void A_Litre_Line_Says_Litre_And_A_Piece_Line_Says_Nothing()
        {
            // The reason the line carries its own unit: the till marks a line weight-based when the
            // quantity is fractional, so without a unit a half-litre of oil printed كجم. The unit the
            // product states wins, whatever the quantity looks like.
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "زيت عافية", Qty = 0.5m, UnitPrice = 68m, IsWeightBased = true, Unit = "litre" });
            s.AddLine(new SaleLine { Name = "شاي", Qty = 2, UnitPrice = 55m, Unit = "piece" });
            s.AddPayment("cash", s.Total);
            s.Close();
            var text = ReceiptBuilder.Build(Ctx(), s);
            Assert.Contains("0.5 لتر", text);
            Assert.DoesNotContain("كجم", text);
            // A piece line prints a bare number even though its unit is known: a receipt that labels
            // every line is a receipt the merchant has to re-learn at the counter.
            var lines = text.Split('\n');
            for (int i = 0; i < lines.Length; i++)
            {
                if (lines[i].Contains("شاي") && i + 1 < lines.Length)
                {
                    Assert.DoesNotContain("قطعة", lines[i + 1]);
                    Assert.Contains("110", lines[i + 1]);
                    break;
                }
            }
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
            // Debt exists only where the cashier declared it (8 Dec ruling): the 60 is entered
            // as آجل rather than arising from the customer being set. What this test pins - the
            // receipt naming the customer and the deferred remainder - is unchanged.
            s.AddPayment("deferred", 60);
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
