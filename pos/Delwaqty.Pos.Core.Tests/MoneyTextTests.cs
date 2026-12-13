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

        /// <summary>
        /// The falsification this fix rests on, pinned rather than described: on a Windows
        /// whose decimal separator is a comma, the culture-blind read of the invariant prefill
        /// is off by a factor of a hundred. A reader can see the size of the error instead of
        /// taking it on trust, and the test fails if the platform ever stops doing this.
        /// </summary>
        [Fact]
        public void The_Culture_Blind_Parse_Reads_Twelve_Fifty_As_Twelve_Hundred_And_Fifty()
        {
            var saved = Thread.CurrentThread.CurrentCulture;
            try
            {
                Thread.CurrentThread.CurrentCulture = new CultureInfo("de-DE");
                decimal naive;
                Assert.True(decimal.TryParse("12.50", out naive));
                Assert.Equal(1250m, naive);
            }
            finally
            {
                Thread.CurrentThread.CurrentCulture = saved;
            }
        }

        /// <summary>
        /// What the boxes prefill is what they read back, whatever Windows the till runs on.
        /// These are the two prefilled boxes: the discount box and InputDialog's amount.
        /// </summary>
        [Theory]
        [InlineData("12.5")]
        [InlineData("25")]
        [InlineData("0.05")]
        [InlineData("12345.75")]
        [InlineData("-12.5")]
        public void Money_Is_Read_Back_As_Written_On_A_Comma_Decimal_Windows(string value)
        {
            var saved = Thread.CurrentThread.CurrentCulture;
            try
            {
                Thread.CurrentThread.CurrentCulture = new CultureInfo("de-DE");
                var v = decimal.Parse(value, CultureInfo.InvariantCulture);
                decimal back;
                Assert.True(MoneyText.TryParse(MoneyText.Money(v), out back));
                Assert.Equal(MoneyText.Round(v), back);
            }
            finally
            {
                Thread.CurrentThread.CurrentCulture = saved;
            }
        }

        /// <summary>
        /// ".5" and "5." are what a person types meaning half a pound and five pounds, and they
        /// are read as 0.5 and 5 - not refused. Refusing is for a separator this app never prints
        /// ("12,5"), the case where reading it generously would silently change the figure by ten.
        /// A half-typed point has no second reading, so there is nothing to be ambiguous about.
        /// </summary>
        [Theory]
        [InlineData(".5", "0.5")]
        [InlineData("5.", "5")]
        [InlineData("0.5", "0.5")]
        [InlineData("5.0", "5")]
        [InlineData(" 5. ", "5")]
        public void A_Half_Typed_Decimal_Point_Is_The_Amount_A_Human_Reads(string typed, string expected)
        {
            var saved = Thread.CurrentThread.CurrentCulture;
            try
            {
                Thread.CurrentThread.CurrentCulture = new CultureInfo("de-DE");
                decimal v;
                Assert.True(MoneyText.TryParse(typed, out v));
                Assert.Equal(decimal.Parse(expected, CultureInfo.InvariantCulture), v);
            }
            finally
            {
                Thread.CurrentThread.CurrentCulture = saved;
            }
        }

        /// <summary>
        /// A comma is refused, not read as a group separator. "12,5" becoming 125 is the same
        /// silent factor of ten in the other direction, so it is refused loudly instead.
        /// </summary>
        [Theory]
        [InlineData("12,5")]
        [InlineData("1,234")]
        [InlineData("1.234,56")]
        [InlineData("")]
        [InlineData("abc")]
        public void A_Separator_This_App_Never_Prints_Is_Refused(string text)
        {
            decimal v;
            Assert.False(MoneyText.TryParse(text, out v));
        }
    }
}
