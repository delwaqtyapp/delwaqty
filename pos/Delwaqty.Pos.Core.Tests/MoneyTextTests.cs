using System.Globalization;
using System.Threading;
using Delwaqty.Pos.Core.Text;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The owner's display rule, pinned per amount: a whole amount prints whole, any
    /// amount carrying a fraction prints exactly two decimals, digits Latin, never
    /// padded. Values arrive as strings because a decimal literal cannot live in an
    /// attribute and a double literal would lose the very cases that matter (1.005 as
    /// a double is 1.00499999..., which is a different number from 1.005).
    /// </summary>
    public class MoneyTextTests
    {
        [Theory]
        [InlineData("25", "25")]
        [InlineData("25.0", "25")]
        [InlineData("100", "100")]
        [InlineData("0", "0")]
        [InlineData("12.5", "12.50")]
        [InlineData("32.5", "32.50")]
        [InlineData("12.25", "12.25")]
        [InlineData("0.05", "0.05")]
        [InlineData("240.5", "240.50")]
        [InlineData("12345.75", "12345.75")]
        [InlineData("-12.5", "-12.50")]
        public void Money_Follows_The_Rule_Per_Amount(string value, string expected)
        {
            var v = decimal.Parse(value, CultureInfo.InvariantCulture);
            Assert.Equal(expected, MoneyText.Money(v));
        }

        /// <summary>
        /// Rounding runs first and the display follows it: a value can cross the
        /// whole/fractional boundary, and the format goes where the rounding took it.
        /// </summary>
        [Theory]
        [InlineData("9.995", "10")]
        [InlineData("0.005", "0.01")]
        [InlineData("0.004", "0")]
        [InlineData("1.005", "1.01")]
        public void Rounding_Happens_Before_The_Format(string value, string expected)
        {
            var v = decimal.Parse(value, CultureInfo.InvariantCulture);
            Assert.Equal(expected, MoneyText.Money(v));
        }

        /// <summary>
        /// The "digits Latin" half of the rule. Nothing in this app sets a culture at
        /// startup, so every one of these surfaces formats under whatever Windows the
        /// shop runs; on an Arabic Windows the current culture renders Arabic-Indic
        /// digits, which a thermal printer does not render reliably and the owner does
        /// not want. This is the test that settles it instead of arguing about it.
        /// </summary>
        [Fact]
        public void Money_Prints_Latin_Digits_Under_An_Arabic_Culture()
        {
            var saved = Thread.CurrentThread.CurrentCulture;
            try
            {
                Thread.CurrentThread.CurrentCulture = new CultureInfo("ar-EG");
                Assert.Equal("12.50", MoneyText.Money(12.5m));
                Assert.Equal("25", MoneyText.Money(25m));
                Assert.Equal("12345.75", MoneyText.Money(12345.75m));
                Assert.Equal("12.50 ج.م", MoneyText.MoneyWithCurrency(12.5m));
            }
            finally
            {
                Thread.CurrentThread.CurrentCulture = saved;
            }
        }
    }
}
