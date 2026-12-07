using System;
using System.Globalization;
using System.Threading;
using Delwaqty.Pos.Core.Text;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The parse side of the money rule, pinned under the cultures a till is actually set
    /// to. MoneyText formats with InvariantCulture, and every money prompt in the till used
    /// to parse with a bare decimal.TryParse - NumberStyles.Number in the MACHINE's culture.
    /// On a till whose Windows uses a comma decimal separator, the "12.50" the till itself
    /// wrote read back as 1250: a 100x price change queued to the merchant's catalog, a
    /// 100x quantity on a weight sale, a 2.5% bulk rise applied as 25%, and - worst - a
    /// price PULLED FROM THE SERVER arriving 100x wrong.
    ///
    /// These cases were written against a copy of the old parse and went red on it before
    /// MoneyText.TryParse existed (PR 1233's first commit: 12.50 read as 1250, 0.5 as 5,
    /// 125.75 as 12575 under de-DE). The copy is gone; the cases now call the parser the
    /// till actually uses, so they measure the shipped code rather than a stand-in.
    /// </summary>
    public class MoneyParseTests
    {
        private static void Under(string culture, Action body)
        {
            var before = Thread.CurrentThread.CurrentCulture;
            try
            {
                Thread.CurrentThread.CurrentCulture = new CultureInfo(culture);
                body();
            }
            finally { Thread.CurrentThread.CurrentCulture = before; }
        }

        [Theory]
        [InlineData("de-DE")]
        [InlineData("ar-EG")]
        [InlineData("en-US")]
        public void A_Dot_Decimal_Reads_The_Same_In_Every_Culture(string culture)
        {
            Under(culture, () =>
            {
                decimal v;
                Assert.True(MoneyText.TryParse("12.50", out v), "12.50 must parse under " + culture);
                Assert.Equal(12.50m, v);
                Assert.True(MoneyText.TryParse("0.5", out v), "a weight quantity 0.5 must parse under " + culture);
                Assert.Equal(0.5m, v);
                Assert.True(MoneyText.TryParse("125.75", out v), "a server price 125.75 must parse under " + culture);
                Assert.Equal(125.75m, v);
                Assert.True(MoneyText.TryParse("-3.25", out v), "-3.25 must parse under " + culture);
                Assert.Equal(-3.25m, v);
            });
        }

        [Theory]
        [InlineData("de-DE")]
        [InlineData("ar-EG")]
        [InlineData("en-US")]
        public void A_Comma_Is_Refused_Rather_Than_Guessed(string culture)
        {
            Under(culture, () =>
            {
                decimal v;
                Assert.False(MoneyText.TryParse("12,50", out v),
                    "a comma decimal must be refused under " + culture + ", it read " + v);
                Assert.False(MoneyText.TryParse("1,234.56", out v),
                    "a group separator must be refused under " + culture + ", it read " + v);
            });
        }

        [Theory]
        [InlineData("de-DE")]
        [InlineData("ar-EG")]
        [InlineData("en-US")]
        public void Arabic_Indic_Digits_Are_Refused_And_Never_Read_As_Zero(string culture)
        {
            Under(culture, () =>
            {
                decimal v;
                Assert.False(MoneyText.TryParse("١٢.٥٠", out v),
                    "Arabic-Indic digits must be refused under " + culture + ", it read " + v);
                // The refusal must not leave a value behind that a caller could use.
                Assert.Equal(0m, v);
            });
        }

        [Theory]
        [InlineData("de-DE")]
        [InlineData("ar-EG")]
        [InlineData("en-US")]
        public void Malformed_And_Empty_Input_Is_Refused(string culture)
        {
            Under(culture, () =>
            {
                decimal v;
                Assert.False(MoneyText.TryParse("12.5.0", out v), "two dots must be refused");
                Assert.False(MoneyText.TryParse("", out v), "empty must be refused");
                Assert.False(MoneyText.TryParse("   ", out v), "blank must be refused");
                Assert.False(MoneyText.TryParse("12.50 ج.م", out v), "a currency mark must be refused");
                Assert.False(MoneyText.TryParse("1 234", out v), "a space must be refused");
                Assert.False(MoneyText.TryParse("1e3", out v), "an exponent must be refused");
                Assert.False(MoneyText.TryParse("12-", out v), "a trailing sign must be refused");
            });
        }

        [Fact]
        public void The_Formatter_And_The_Parser_Agree_Under_A_Comma_Culture()
        {
            Under("de-DE", () =>
            {
                // The round trip that was broken: what Money prints, TryParse reads back.
                foreach (var amount in new[] { 0m, 5m, 12.5m, 1000.5m, 99999.99m })
                {
                    decimal back;
                    Assert.True(MoneyText.TryParse(MoneyText.Money(amount), out back),
                        "the till cannot read its own output for " + amount);
                    Assert.Equal(amount, back);
                }
            });
        }
    }
}
