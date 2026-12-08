using System.Globalization;
using System.Threading;
using Delwaqty.Pos.Core.Text;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// Every money box in the till prefills from <see cref="MoneyText.Money"/>, which writes
    /// invariant text ("12.50"), and every one of them read the answer back with the current
    /// culture's parser. On a Windows whose decimal separator is a comma - de, fr, ru, tr - that
    /// reads 12.50 as 1250, because "." is that culture's group separator. A discount of 12.50
    /// became 1250.00, a price change of 12.50 was enqueued as 1250, and nothing on screen said so.
    ///
    /// The rule the parser has to keep, and the reason these tests name cultures explicitly:
    /// a person types an amount with the separator their keyboard offers, and this app writes one
    /// with a dot. Both have to read the same on any machine, because the box is prefilled with one
    /// and typed over with the other.
    ///
    /// The tests set the thread's culture rather than the process default: the parser must not
    /// depend on either, and a test that changed the process default would leak into every other
    /// test in this assembly.
    /// </summary>
    public class MoneyTextParseTests
    {
        private const string CommaDecimal = "de-DE";   // 12,50 is 12.50 here; 12.50 is twelve hundred fifty
        private const string DotDecimal = "en-US";

        private static bool Try(string text, string culture, out decimal value)
        {
            var previous = Thread.CurrentThread.CurrentCulture;
            try
            {
                Thread.CurrentThread.CurrentCulture = new CultureInfo(culture);
                return MoneyText.TryParse(text, out value);
            }
            finally
            {
                Thread.CurrentThread.CurrentCulture = previous;
            }
        }

        private static decimal Reads(string text, string culture)
        {
            decimal value;
            Assert.True(Try(text, culture, out value), "'" + text + "' did not read as an amount on " + culture);
            return value;
        }

        [Fact]
        public void A_Dot_Amount_Reads_As_Written_On_A_Comma_Decimal_Machine()
        {
            Assert.Equal(12.50m, Reads("12.50", CommaDecimal));
        }

        [Fact]
        public void A_Comma_Amount_Reads_As_Written_On_A_Comma_Decimal_Machine()
        {
            Assert.Equal(12.50m, Reads("12,50", CommaDecimal));
        }

        [Fact]
        public void A_Comma_Amount_Reads_As_Written_On_A_Dot_Decimal_Machine()
        {
            Assert.Equal(12.50m, Reads("12,50", DotDecimal));
        }

        [Fact]
        public void A_Dot_Amount_Reads_As_Written_On_A_Dot_Decimal_Machine()
        {
            Assert.Equal(12.50m, Reads("12.50", DotDecimal));
        }

        [Fact]
        public void A_Box_Prefilled_From_The_Formatter_Reads_Back_As_The_Same_Amount()
        {
            // The production path, end to end: the box is filled from MoneyText.Money and the
            // cashier presses OK without touching it. If these two disagree the till has changed
            // the amount without anybody typing anything.
            foreach (var amount in new[] { 12.50m, 25m, 0.01m, 1250m })
            {
                var text = MoneyText.Money(amount);
                Assert.Equal(amount, Reads(text, CommaDecimal));
                Assert.Equal(amount, Reads(text, DotDecimal));
            }
        }

        [Fact]
        public void A_Whole_Amount_Reads_On_Either_Machine()
        {
            Assert.Equal(1250m, Reads("1250", CommaDecimal));
            Assert.Equal(1250m, Reads("1250", DotDecimal));
        }

        [Fact]
        public void Zero_Is_An_Amount()
        {
            // A discount of nothing is a real answer and the discount box accepts it.
            Assert.Equal(0m, Reads("0", CommaDecimal));
        }

        [Fact]
        public void Grouping_Is_Refused_Rather_Than_Guessed()
        {
            // "1,234" is 1234 to a comma-decimal reader and 1.234 to a dot-decimal one. The two
            // readings differ by a factor of a thousand and no screen can tell them apart after
            // the fact, so the parser refuses rather than picks. A cashier who meant 1234 types
            // 1234, which reads the same everywhere.
            decimal value;
            Assert.False(Try("1,234", CommaDecimal, out value));
            Assert.False(Try("1.234", DotDecimal, out value));
        }

        [Fact]
        public void More_Than_Two_Decimals_Is_Refused()
        {
            decimal value;
            Assert.False(Try("12.505", CommaDecimal, out value));
            Assert.False(Try("12,505", DotDecimal, out value));
        }

        [Fact]
        public void Nothing_Is_Not_An_Amount()
        {
            decimal value;
            Assert.False(Try("", CommaDecimal, out value));
            Assert.False(Try("   ", CommaDecimal, out value));
            Assert.False(Try(null, CommaDecimal, out value));
            Assert.False(Try("abc", CommaDecimal, out value));
            Assert.False(Try("12.50.1", CommaDecimal, out value));
        }

        [Fact]
        public void Surrounding_Space_Does_Not_Change_The_Amount()
        {
            Assert.Equal(12.50m, Reads("  12.50 ", CommaDecimal));
            Assert.Equal(12.50m, Reads(" 12,50  ", CommaDecimal));
        }
    }
}
