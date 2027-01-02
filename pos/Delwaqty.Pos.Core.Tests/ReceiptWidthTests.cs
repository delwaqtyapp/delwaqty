using System;
using System.Collections.Generic;
using Delwaqty.Pos.Core.Sales;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The 80mm receipt is 42 columns and every line has to fit inside that, including
    /// the line-item row. That row used to be built as a 42-character Pad and then have
    /// three spaces prepended, so it reached the printer at 45 and a 42-column printer
    /// wrapped the trailing three characters of the total column - the last characters
    /// of the money, which is the worst three characters on the paper to lose.
    ///
    /// The fixture is deliberately the hard case: a long product name, a line with
    /// piastres, and a six-figure line total. A width test that only tries round numbers
    /// would pass on the old code.
    /// </summary>
    public class ReceiptWidthTests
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
        public void Every_Line_Fits_The_Printer_With_Piastres_And_A_Six_Figure_Total()
        {
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "زيت عافية دوار الشمس عبوة 2 لتر", Qty = 1, UnitPrice = 12345.75m });
            s.AddLine(new SaleLine { Name = "لبن جهينة 1 لتر", Qty = 1, UnitPrice = 12.5m });
            s.AddLine(new SaleLine { Name = "خبز بلدي", Qty = 2, UnitPrice = 6m });
            s.AddPayment("cash", s.Total);
            s.Close();

            var text = ReceiptBuilder.Build(Ctx(), s);
            var lines = new List<string>();
            foreach (var raw in text.Split('\n'))
            {
                var line = raw.TrimEnd('\r');
                lines.Add(line);
                Assert.True(line.Length <= ReceiptBuilder.Width,
                    "a line is " + line.Length + " columns in a " + ReceiptBuilder.Width + "-column receipt: [" + line + "]");
            }

            // The money itself is never what gets trimmed.
            Assert.Contains("12345.75", text);
            Assert.Contains("12.50", text);
            Assert.Contains("12370.25", text);

            // And both halves of the rule appear on one receipt: the bread line is whole
            // and reads "12", the milk line carries piastres and reads "12.50". A receipt
            // that only showed fractional amounts would prove the easy half of the rule.
            var bread = lines.FindIndex(l => l == "خبز بلدي");
            Assert.True(bread >= 0, "the bread line is missing from the receipt");
            var breadRow = lines[bread + 1];
            Assert.Equal(ReceiptBuilder.Width, breadRow.Length);
            Assert.Equal("       12", breadRow.Substring(breadRow.Length - 9));
        }

        /// <summary>
        /// The line-item row is the only row built from four fixed columns, so it gets its
        /// own assertion: exactly the printer width, and the total is the last thing on it.
        /// </summary>
        [Fact]
        public void A_Wide_Quantity_Never_Eats_The_Amount()
        {
            var s = new SaleBuilder();
            // 100.5 kg at 340.55 is 34,225.28. Before this fix the row printed "34225.2": the quantity
            // cell overflowed into the money and the row's closing TrimTo cut the total's last digit.
            s.AddLine(new SaleLine { Name = "أرز", Qty = 100.5m, UnitPrice = 340.55m, IsWeightBased = true, Unit = "kg" });
            // And a three-decimal quantity, which this same change is what made reachable.
            s.AddLine(new SaleLine { Name = "لحمة", Qty = 2.555m, UnitPrice = 340m, IsWeightBased = true, Unit = "kg" });
            s.AddPayment("cash", s.Total);
            s.Close();
            var text = ReceiptBuilder.Build(Ctx(), s);
            Assert.Contains("34225.28", text);
            Assert.Contains("868.70", text);
            Assert.Contains("100.5 كجم", text);
            Assert.Contains("2.555 كجم", text);
            foreach (var raw in text.Split('\n'))
            {
                var line = raw.TrimEnd('\r');
                Assert.True(line.Length <= ReceiptBuilder.Width,
                    "a line is " + line.Length + " columns in a " + ReceiptBuilder.Width + "-column receipt: [" + line + "]");
            }

            // A quantity too wide to share the row at all goes on its own line, whole, and the money
            // keeps its columns - the branch exists so no future width can eat an amount.
            var s2 = new SaleBuilder();
            s2.AddLine(new SaleLine { Name = "x", Qty = 1234567890123456789m, UnitPrice = 12.34m, IsWeightBased = true, Unit = "kg" });
            s2.AddPayment("cash", s2.Total);
            s2.Close();
            var wide = ReceiptBuilder.Build(Ctx(), s2);
            Assert.Contains("1234567890123456789 كجم", wide);
            Assert.Contains("12.34", wide);
            foreach (var raw in wide.Split('\n'))
            {
                var line = raw.TrimEnd('\r');
                Assert.True(line.Length <= ReceiptBuilder.Width,
                    "an over-wide quantity pushed a line to " + line.Length + " columns: [" + line + "]");
            }
        }

        [Fact]
        public void The_Line_Item_Row_Is_Exactly_The_Printer_Width()
        {
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "زيت عافية دوار الشمس عبوة 2 لتر", Qty = 1, UnitPrice = 12345.75m });
            s.AddPayment("cash", s.Total);
            s.Close();

            var text = ReceiptBuilder.Build(Ctx(), s);
            string itemRow = null;
            foreach (var raw in text.Split('\n'))
            {
                var line = raw.TrimEnd('\r');
                if (line.EndsWith("12345.75", StringComparison.Ordinal)) { itemRow = line; break; }
            }

            Assert.NotNull(itemRow);
            Assert.Equal(ReceiptBuilder.Width, itemRow.Length);
            Assert.StartsWith("   ", itemRow);
        }
    }
}
