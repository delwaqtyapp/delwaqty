using System;
using System.Collections.Generic;
using System.Globalization;
using System.Threading;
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
        /// <summary>
        /// A quantity wide enough to overflow its column must not eat the money. Before this
        /// was fixed the row was built to 42 and then trimmed from the END, so a weight
        /// quantity of 1000.5 (printed "1000.50", one character wider than its column) cut
        /// the last digit of the line total: 10005 printed as 1000.
        /// </summary>
        [Fact]
        public void A_Weight_Quantity_Does_Not_Eat_The_Line_Total()
        {
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "أرز بالكيلو", Qty = 1000.5m, UnitPrice = 10m });
            s.AddPayment("cash", s.Total);
            s.Close();

            var text = ReceiptBuilder.Build(Ctx(), s);
            Assert.Contains("10005", text);
            foreach (var raw in text.Split('\n'))
            {
                var line = raw.TrimEnd('\r');
                Assert.True(line.Length <= ReceiptBuilder.Width,
                    "a line is " + line.Length + " columns in a " + ReceiptBuilder.Width + "-column receipt: [" + line + "]");
            }
        }

        /// <summary>
        /// The other half of the Arabic-digit decision. The parser refuses Arabic-Indic
        /// digits, which is a refusal a cashier will meet - so the paper must not depend on
        /// them: on an Arabic Windows the receipt still prints money in Latin digits, which
        /// is what the owner asked for and what an Egyptian cashier reads without being
        /// taught a second numeral system at the till.
        /// </summary>
        [Fact]
        public void The_Receipt_Prints_Latin_Digits_Under_An_Arabic_Culture()
        {
            var before = Thread.CurrentThread.CurrentCulture;
            try
            {
                Thread.CurrentThread.CurrentCulture = new CultureInfo("ar-EG");
                var s = new SaleBuilder();
                s.AddLine(new SaleLine { Name = "لبن جهينة 1 لتر", Qty = 2, UnitPrice = 12.5m });
                s.AddPayment("cash", s.Total);
                s.Close();

                var text = ReceiptBuilder.Build(Ctx(), s);

                // Ordinal on purpose. A culture-sensitive search under ar-EG treats the
                // Arabic-Indic zero as equal to the Latin zero, so the first version of
                // this test matched the "0" in the shop's phone number and went red on a
                // receipt that was already correct. The comparison has to be byte-for-byte
                // or the check cannot tell the two numeral systems apart.
                Assert.Contains("12.50", text, StringComparison.Ordinal);
                Assert.Contains("25", text, StringComparison.Ordinal);

                // Prove the instrument can tell "no Arabic-Indic digit" from "did not look":
                // the same predicate has to find one when one is there.
                Assert.True(HasArabicIndic("الإجمالي: ١٢.٥٠"),
                    "the digit check cannot see Arabic-Indic digits at all, so its silence about the receipt means nothing");
                Assert.False(HasArabicIndic(text),
                    "the receipt printed Arabic-Indic digits under ar-EG:\n" + text);
            }
            finally { Thread.CurrentThread.CurrentCulture = before; }
        }

        /// <summary>
        /// The absurd line: a quantity and a price so wide that the three money columns
        /// cannot share a 42-column row. The receipt must still print, the amount must be
        /// whole on one line, and this shape is NOT required to be 42 columns - which is
        /// why it is asserted here and not folded into the all-lines-fit test.
        /// </summary>
        [Fact]
        public void An_Absurd_Line_Prints_The_Total_Whole_On_Its_Own_Line()
        {
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "صنف", Qty = 1234567890.5m, UnitPrice = 1234567890.25m });
            s.AddPayment("cash", s.Total);
            s.Close();

            var totalText = Delwaqty.Pos.Core.Text.MoneyText.Money(s.Lines[0].Total);
            var text = ReceiptBuilder.Build(Ctx(), s);
            var found = false;
            foreach (var raw in text.Split('\n'))
            {
                if (raw.TrimEnd('\r').TrimEnd().EndsWith(totalText, StringComparison.Ordinal)) { found = true; break; }
            }
            Assert.True(found, "the line total " + totalText + " is not whole on any single line of:\n" + text);
            Assert.DoesNotContain("***", text);
        }

        /// <summary>Ordinal by construction: a codepoint range, not a culture-aware compare.</summary>
        private static bool HasArabicIndic(string s)
        {
            foreach (var ch in s)
            {
                if (ch >= '\u0660' && ch <= '\u0669') return true;
            }
            return false;
        }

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
