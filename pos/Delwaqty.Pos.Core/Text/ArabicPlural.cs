namespace Delwaqty.Pos.Core.Text
{
    /// <summary>
    /// A count in front of an Arabic noun, with the form the noun takes at that count.
    ///
    /// The rest of the till already does this by hand, word by word ("باقي يوم واحد",
    /// "باقي يومين", "5 أيام", "12 يوم" in the status strip). Written once here because a
    /// number in front of a fixed noun is right at 3 and wrong at 1 and at 11, and that is
    /// the kind of wrong nobody sees in a screenshot taken with 3 in it.
    ///
    /// Arabic counts the noun in four ranges: one, two, three to ten, and eleven and up.
    /// Zero is its own sentence ("مافيش ..."), because "0 فواتير" is not how anyone says it.
    /// </summary>
    public static class ArabicPlural
    {
        /// <param name="zero">The whole phrase at zero, e.g. "مافيش فواتير".</param>
        /// <param name="one">The whole phrase at one, e.g. "فاتورة واحدة".</param>
        /// <param name="two">The whole phrase at two, e.g. "فاتورتين".</param>
        /// <param name="few">Three to ten, with {0} where the number goes, e.g. "{0} فواتير".</param>
        /// <param name="many">Eleven and up, with {0} where the number goes, e.g. "{0} فاتورة".</param>
        public static string Count(int n, string zero, string one, string two, string few, string many)
        {
            if (n <= 0) return zero;
            if (n == 1) return one;
            if (n == 2) return two;
            if (n <= 10) return string.Format(few, n);
            return string.Format(many, n);
        }
    }
}
