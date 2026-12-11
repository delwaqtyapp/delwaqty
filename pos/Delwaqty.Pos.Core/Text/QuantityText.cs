using System.Globalization;

namespace Delwaqty.Pos.Core.Text
{
    /// <summary>
    /// Read the count a shopkeeper types into a stock field.
    ///
    /// Three outcomes, and they are three different facts, which is why this answers a question
    /// rather than returning a number:
    ///   - blank means "I did not count this": untracked, and the value is null;
    ///   - a whole number of zero or more is a count, and 0 is a real one (counted, none left);
    ///   - anything else is a typo, and the caller must refuse it at the field.
    ///
    /// The defect this closes, in both directions. The publish path used to invent 0 for an
    /// uncounted item, which made a whole catalogue unsellable; the first fix for that then read
    /// "abc" and "-5" as blank, so a typo silently created an untracked product instead. Blank
    /// and invalid are different facts: one is a decision, the other is a mistake, and converting
    /// a mistake into a decision is the same class of defect as the zero was.
    ///
    /// Invariant, like <see cref="MoneyText"/>: a count typed on an Arabic Windows must read the
    /// same as one typed anywhere else, and no group separator is allowed, so "1,000" is refused
    /// rather than read as 1.
    /// </summary>
    public static class QuantityText
    {
        /// <summary>
        /// True when the text is a count this app can save: blank (null), or a whole number of
        /// zero or more. False means the field must be refused and corrected, never guessed at.
        /// </summary>
        public static bool TryParse(string text, out int? stock)
        {
            stock = null;
            var s = (text ?? "").Trim();
            if (s.Length == 0) return true;
            if (!int.TryParse(s, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out var v))
                return false;
            if (v < 0) return false;
            stock = v;
            return true;
        }
    }
}
