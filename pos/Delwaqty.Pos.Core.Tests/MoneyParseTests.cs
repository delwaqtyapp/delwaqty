using System.Globalization;
using System.Threading;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The parse side of the money rule, under the cultures a till is actually set to.
    ///
    /// The defect these measure: MoneyText formats with InvariantCulture, and every money
    /// prompt in the till parsed with a bare decimal.TryParse(text, out v) - NumberStyles.
    /// Number in the MACHINE's culture. On a till whose Windows uses a comma decimal
    /// separator, the "12.50" the till itself wrote reads back as 1250: a 100x price change
    /// queued to the merchant's catalog, a 100x quantity on a weight sale, a 2.5% bulk rise
    /// applied as 25%, and - worst - a price PULLED FROM THE SERVER arriving 100x wrong.
    ///
    /// Today() below is a byte-for-byte copy of InputDialog.xaml.cs:34, the parse that runs
    /// in every amount prompt. It is a copy only because that dialog is WPF and cannot be
    /// called from this test project, and it is the code under test until the fix lands:
    /// the fix deletes this copy and the cases below call MoneyText.TryParse instead. The
    /// copy must not outlive that commit - a second parse implementation in a test file is
    /// how the next person reintroduces the bug.
    /// </summary>
    public class MoneyParseTests
    {
        /// <summary>The parse that runs today, copied from InputDialog.xaml.cs:34.</summary>
        private static bool Today(string text, out decimal value)
        {
            return decimal.TryParse(text.Trim(), out value);
        }

        private static void Under(string culture, System.Action body)
        {
            var before = Thread.CurrentThread.CurrentCulture;
            try
            {
                Thread.CurrentThread.CurrentCulture = new CultureInfo(culture);
                body();
            }
            finally { Thread.CurrentThread.CurrentCulture = before; }
        }

        [Fact]
        public void The_Till_Reads_Its_Own_Twelve_Fifty_As_Twelve_Fifty()
        {
            Under("de-DE", () =>
            {
                decimal v;
                Assert.True(Today("12.50", out v), "12.50 did not parse at all under de-DE");
                Assert.Equal(12.50m, v);
            });
        }

        [Fact]
        public void The_Till_Reads_A_Weight_Quantity_As_Typed()
        {
            Under("de-DE", () =>
            {
                decimal v;
                Assert.True(Today("0.5", out v), "0.5 did not parse at all under de-DE");
                Assert.Equal(0.5m, v);
            });
        }

        [Fact]
        public void The_Till_Reads_A_Server_Price_As_Sent()
        {
            Under("de-DE", () =>
            {
                decimal v;
                Assert.True(Today("125.75", out v), "125.75 did not parse at all under de-DE");
                Assert.Equal(125.75m, v);
            });
        }
    }
}
