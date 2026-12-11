using Delwaqty.Pos.Core.Text;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The three outcomes a stock field can have, pinned apart: blank is untracked (null), a
    /// count of zero or more is a count, and everything else is a typo the dialog must refuse.
    /// The cases that matter are the ones the first fix got wrong - "abc" and "-5" are refused,
    /// not read as blank - because a typo is not a decision. The zero case matters for the other
    /// direction: the old code invented 0 where the person had counted nothing at all, so a
    /// tracked zero has to stay reachable by typing it and only by typing it.
    /// </summary>
    public class QuantityTextTests
    {
        [Theory]
        [InlineData(null)]
        [InlineData("")]
        [InlineData("   ")]
        [InlineData("\t")]
        public void Blank_Is_Untracked_Not_Zero(string text)
        {
            Assert.True(QuantityText.TryParse(text, out var stock));
            Assert.Null(stock);
        }

        [Theory]
        [InlineData("0", 0)]
        [InlineData("12", 12)]
        [InlineData(" 7 ", 7)]
        [InlineData("+3", 3)]
        [InlineData("0005", 5)]
        public void A_Count_Is_Read_As_Typed(string text, int expected)
        {
            Assert.True(QuantityText.TryParse(text, out var stock));
            Assert.Equal<int?>(expected, stock);
        }

        [Theory]
        [InlineData("abc")]
        [InlineData("12k")]
        [InlineData("-5")]
        [InlineData("-1")]
        [InlineData("12.5")]
        [InlineData("12,5")]
        [InlineData("1,000")]
        [InlineData("99999999999")]
        public void A_Typo_Is_Refused_Rather_Than_Read_As_Blank(string text)
        {
            Assert.False(QuantityText.TryParse(text, out var stock));
            Assert.Null(stock);
        }
    }
}
