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
        [Fact]
        public void Money_Box_Reads_Arabic_Indic_Digits()
        {
            // The merchant types on an Arabic keyboard. This is not a locale question: the
            // digits are a keyboard's output, not a culture's, so no culture is set here.
            decimal v;
            Assert.True(MoneyText.TryParse("\u0662\u0665", out v)); Assert.Equal(25m, v);
            Assert.True(MoneyText.TryParse("\u0661\u0662\u066B\u0665\u0660", out v)); Assert.Equal(12.50m, v);
            Assert.True(MoneyText.TryParse("\u0661\u0662,\u0665", out v)); Assert.Equal(12.5m, v);
            // The grouping shape stays refused, and stays refused in Arabic digits: translating
            // the digits must not translate the ambiguity away.
            Assert.False(MoneyText.TryParse("\u0661,\u0662\u0663\u0664", out v));
        }

        private const string CommaDecimal = "de-DE";   // 12,50 is 12.50 here; 12.50 is twelve hundred fifty
        private const string DotDecimal = "en-US";

        private static bool TryQuantity(string text, string culture, out decimal value)
        {
            var previous = Thread.CurrentThread.CurrentCulture;
            try
            {
                Thread.CurrentThread.CurrentCulture = new CultureInfo(culture);
                string ignored;
                return MoneyText.TryParseQuantity(text, out value, out ignored);
            }
            finally
            {
                Thread.CurrentThread.CurrentCulture = previous;
            }
        }

        private static bool TryQuantityProblem(string text, string culture, out decimal value, out string problem)
        {
            var previous = Thread.CurrentThread.CurrentCulture;
            try
            {
                Thread.CurrentThread.CurrentCulture = new CultureInfo(culture);
                return MoneyText.TryParseQuantity(text, out value, out problem);
            }
            finally
            {
                Thread.CurrentThread.CurrentCulture = previous;
            }
        }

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

        [Theory]
        [InlineData("0.125", DotDecimal)]
        [InlineData("0,125", CommaDecimal)]
        [InlineData("2.5", DotDecimal)]
        [InlineData("2,5", CommaDecimal)]
        public void A_Quantity_Keeps_Three_Decimals_Because_A_Shop_Sells_By_Weight(string text, string culture)
        {
            // The quick-line box asks for kilos - "بالكيلو مثل 0.5" - and the money parser's two
            // decimals refused 0.125 kg. A quantity is not money and does not borrow its precision.
            decimal value;
            Assert.True(TryQuantity(text, culture, out value), "quantity did not read: " + text + " on " + culture);
            Assert.Equal(decimal.Parse(text.Replace(',', '.'), CultureInfo.InvariantCulture), value);
        }

        [Fact]
        public void The_Money_Parser_Still_Refuses_A_Third_Decimal()
        {
            // The two parsers share every rule except the number of decimals, and that difference
            // is the whole point: money with three decimals is a figure this app cannot print.
            decimal money, quantity;
            Assert.False(Try("0.125", DotDecimal, out money));
            Assert.True(TryQuantity("0.125", DotDecimal, out quantity));
        }

        [Fact]
        public void A_Quantity_Of_Four_Decimals_Is_Refused()
        {
            decimal value;
            Assert.False(TryQuantity("0.1234", DotDecimal, out value));
        }

        [Theory]
        [InlineData("12.", DotDecimal)]
        [InlineData("12,", CommaDecimal)]
        public void A_Trailing_Separator_Is_The_Number_Before_It(string text, string culture)
        {
            // "12." is a keystroke on the way to 12.00, not a different number. Refusing it meant
            // a cashier who typed it and clicked Pay had the discount reverted to the previous
            // one instead of charged - the intent lost with nothing said.
            decimal value;
            Assert.True(Try(text, culture, out value), "trailing separator refused: " + text);
            Assert.Equal(12m, value);
        }

        [Fact]
        public void A_Lone_Separator_Is_Still_Not_A_Number()
        {
            decimal value;
            Assert.False(Try(".", DotDecimal, out value));
            Assert.False(Try(",", CommaDecimal, out value));
            Assert.False(Try("-.", DotDecimal, out value));
        }

        [Theory]
        [InlineData("12.505.", DotDecimal)]
        [InlineData("1.2.", DotDecimal)]
        [InlineData("0.1234.", DotDecimal)]
        [InlineData("0.004.", DotDecimal)]
        public void A_Second_Separator_Is_Refused_Even_When_The_Last_One_Trails(string text, string culture)
        {
            // The trailing-separator rule drops the separator and keeps the digits, and it ran
            // before anything counted separators. "12.505." lost its last dot, reached
            // decimal.TryParse as 12.505 and came back as a figure past the two-decimal cap -
            // the cap was skipped along with the separator.
            decimal value;
            Assert.False(Try(text, culture, out value), "a second separator was accepted: " + text);
        }

        [Theory]
        [InlineData("1,234", CommaDecimal)]
        [InlineData("1.234", DotDecimal)]
        [InlineData("12,345", CommaDecimal)]
        [InlineData("123,456", DotDecimal)]
        public void An_Ambiguous_Quantity_Is_Refused_And_Says_Both_Readings(string text, string culture)
        {
            // A quantity is the one box where both readings are legal, so the parser cannot pick:
            // 1.234 kg and 1234 pieces are both things a shop sells. It refuses and says how to
            // type each one instead of choosing a factor of a thousand for the cashier.
            decimal value;
            string problem;
            Assert.False(TryQuantityProblem(text, culture, out value, out problem),
                "an ambiguous quantity was accepted: " + text);
            Assert.False(string.IsNullOrEmpty(problem), "the refusal has to say why: " + text);
            // The two readings are this input's own digits: the separator read as a decimal point,
            // and the same digits with it removed. Derived rather than hardcoded - the first
            // version asserted the readings of "1,234" against every row, so the two rows with
            // longer inputs failed on a message that was right.
            var sepAt = text.IndexOfAny(new[] { ',', '.' });
            var whole = text.Substring(0, sepAt);
            var frac = text.Substring(sepAt + 1);
            Assert.Contains(whole + "." + frac, problem);
            Assert.Contains(whole + frac, problem);
        }

        [Theory]
        [InlineData("1,234", CommaDecimal)]
        [InlineData("1.234", DotDecimal)]
        [InlineData("12,345", CommaDecimal)]
        public void An_Ambiguous_Quantity_Cannot_Be_Refused_Without_The_Reason(string text, string culture)
        {
            // The refusal used to be reachable only through one overload, and every quantity box
            // in the till called the other - so the cashier's entry points read 1,234 as 1.234
            // while the tests, which asked for the message, saw a refusal. There is one typed
            // entry point now, and it hands back the reason on every refusal, so a box cannot
            // show "enter a valid number" over a number that is valid.
            decimal value;
            string problem;
            Assert.False(TryQuantityProblem(text, culture, out value, out problem),
                "an ambiguous quantity was accepted: " + text);
            Assert.False(string.IsNullOrEmpty(problem), "refused without saying why: " + text);
        }

        [Fact]
        public void The_Counted_Box_Puts_The_Pieces_Reading_First()
        {
            // The count box knows it takes pieces, so the likely reading is the first one the
            // cashier sees. Both are always there, and neither is chosen for him.
            decimal value;
            string problem;
            // The clauses, not the digits: the message header joins the two halves of what he
            // typed ("1234"), so searching for the digits finds the header first in both orders
            // and cannot tell them apart. The first version of this test did exactly that and
            // failed on a message that was right.
            Assert.False(MoneyText.TryParseQuantity("1,234", out value, out problem, countedFirst: true));
            var piecesAt = problem.IndexOf("لو قطع");
            var weightAt = problem.IndexOf("لو وزن");
            Assert.True(piecesAt >= 0 && weightAt >= 0, "both readings have to be in the message: " + problem);
            Assert.True(piecesAt < weightAt, "the pieces reading leads in the count box: " + problem);
            Assert.Contains("1.234", problem);
            Assert.Contains("1234 من غير الفاصلة", problem);

            Assert.False(MoneyText.TryParseQuantity("1,234", out value, out problem));
            Assert.True(problem.IndexOf("لو وزن") < problem.IndexOf("لو قطع"),
                "a box that does not know its product keeps the weight reading first: " + problem);
        }

        [Fact]
        public void A_Server_Quantity_Is_Read_Even_In_The_Ambiguous_Shape()
        {
            // The split that keeps the guard honest. A person typing 1.234 may have meant 1234; a
            // server writing 1.234 means a weight. Reading the server's figure through the
            // typed-box rule would drop a stock number the shop sells by, which is the regression
            // this pair exists to prevent.
            decimal value;
            Assert.True(MoneyText.TryParseServerQuantity("1.234", out value), "a server weight was refused");
            Assert.Equal(1.234m, value);
            Assert.True(MoneyText.TryParseServerQuantity("0.125", out value));
            Assert.Equal(0.125m, value);

            decimal typed;
            Assert.False(TryQuantity("1.234", DotDecimal, out typed),
                "the typed-box rule has to keep refusing the shape a person could mean either way");
        }

        [Fact]
        public void Arabic_Indic_Digits_Are_Read_And_Two_Separators_Are_Refused()
        {
            // This test used to assert the opposite for the first case, and the opposite was a
            // defect: an Egyptian merchant's keyboard produces Arabic-Indic digits, and a till
            // that refuses them refuses a figure the cashier can read on his own screen. The
            // digits are translated; what stays refused is the ambiguity, because a separator
            // cannot be translated without deciding what the cashier meant.
            decimal value;
            string problem;
            Assert.True(MoneyText.TryParseQuantity("\u0661\u0662\u0663\u0664", out value, out problem),
                "Arabic-Indic digits are a figure, not a slip");
            Assert.Equal(1234m, value);
            Assert.False(MoneyText.TryParseQuantity("1,234.5", out value, out problem),
                "a comma and a dot together were read as a quantity");
            Assert.False(MoneyText.TryParseQuantity("\u0661,\u0662\u0663\u0664", out value, out problem),
                "the grouping shape stayed accepted once its digits were translated");
        }

        [Theory]
        [InlineData("0,125", CommaDecimal, "0.125")]   // a leading zero settles it: no grouping starts with one
        [InlineData("12,5", CommaDecimal, "12.5")]     // one decimal is a decimal
        [InlineData("1234", DotDecimal, "1234")]       // no separator, no ambiguity
        [InlineData("1234,567", CommaDecimal, "1234.567")]  // four digits before it is not a grouping
        public void A_Quantity_That_Is_Not_Ambiguous_Still_Reads(string text, string culture, string expected)
        {
            decimal value;
            Assert.True(TryQuantity(text, culture, out value), "quantity refused: " + text);
            Assert.Equal(decimal.Parse(expected, CultureInfo.InvariantCulture), value);
        }

        [Fact]
        public void The_Ambiguity_Rule_Does_Not_Reach_Money()
        {
            // Money already refuses three decimals, so the shape that is ambiguous for a quantity
            // never gets as far as the quantity rule there. This pins that the two parsers did
            // not grow a shared behaviour the money box would now accept.
            decimal value;
            string problem;
            Assert.False(Try("1.234", DotDecimal, out value));
            Assert.False(Try("1,234", CommaDecimal, out value));
            Assert.False(Try("12.505", DotDecimal, out value));
            Assert.True(MoneyText.TryParseQuantity("1.234", out value, out problem) == false);
        }
    }
}
