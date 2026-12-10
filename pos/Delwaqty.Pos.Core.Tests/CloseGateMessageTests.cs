using System;
using Delwaqty.Pos.Core.Sync;
using Delwaqty.Pos.Core.Text;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The refusal a cashier reads. The count carries the noun's form, because "1 فواتير" is
    /// the kind of wrong a screenshot taken at 3 never shows. The list's name in the sentence is
    /// the list's own title, asserted here so the instruction cannot point at a word the screen
    /// does not carry.
    /// </summary>
    public class CloseGateMessageTests
    {
        [Theory]
        [InlineData(0, "مافيش فواتير")]
        [InlineData(1, "فاتورة واحدة")]
        [InlineData(2, "فاتورتين")]
        [InlineData(3, "3 فواتير")]
        [InlineData(10, "10 فواتير")]
        [InlineData(11, "11 فاتورة")]
        [InlineData(120, "120 فاتورة")]
        public void The_Count_Takes_The_Form_The_Number_Asks_For(int n, string expected)
        {
            var actual = ArabicPlural.Count(n,
                zero: "مافيش فواتير", one: "فاتورة واحدة", two: "فاتورتين",
                few: "{0} فواتير", many: "{0} فاتورة");
            Assert.Equal(expected, actual);
        }

        [Fact]
        public void The_Refusal_Says_One_Bill_In_The_Singular_And_Two_In_The_Dual()
        {
            Assert.Contains("فيها فاتورة واحدة.", CloseGateMessage.Refusal(1, false));
            Assert.Contains("فيها فاتورتين.", CloseGateMessage.Refusal(2, false));
            Assert.Contains("فيها 3 فواتير.", CloseGateMessage.Refusal(3, false));
            Assert.Contains("فيها 11 فاتورة.", CloseGateMessage.Refusal(11, false));
        }

        [Fact]
        public void The_Refusal_Points_At_The_Lists_Own_Title()
        {
            Assert.Contains("«" + CloseGateMessage.PanelTitle + "»", CloseGateMessage.Refusal(4, false));
        }

        [Fact]
        public void The_Way_Out_Is_In_The_Message_Only_Once_The_Override_Exists()
        {
            var without = CloseGateMessage.Refusal(4, overrideAvailable: false);
            var with = CloseGateMessage.Refusal(4, overrideAvailable: true);

            Assert.DoesNotContain("اقفل وسجّل", without);
            Assert.Contains("اقفل وسجّل", with);
            // Without the override the message is still a complete instruction: it tells him to
            // review the list and resend, and ends on a full stop rather than on a promise.
            Assert.EndsWith("وابعت اللي اتصحح.", without);
            // With it, the way out is the last thing he reads, not something he has to find.
            Assert.EndsWith("وهيسألك السبب.", with);
        }
    }
}
