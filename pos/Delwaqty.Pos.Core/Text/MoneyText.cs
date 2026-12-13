using System;
using System.Globalization;

namespace Delwaqty.Pos.Core.Text
{
    /// <summary>
    /// The one way this app prints money. Owner's rule (voice notes, 2026-12-07):
    /// a whole amount prints whole ("25"), any amount with a fraction prints exactly
    /// two decimals ("12.50"), digits Latin, never padded - and the rule is per
    /// amount, not per column, so one receipt may carry both "25" and "12.50".
    ///
    /// Rounding runs first and the display follows it: 9.995 rounds to 10.00 and
    /// prints "10", 0.005 rounds to 0.01 and prints "0.01". A value can therefore
    /// cross the whole/fractional boundary and the format follows it there, which is
    /// why this is one function and not a decision each caller makes.
    ///
    /// MidpointRounding.AwayFromZero, not the decimal default (ToEven): 0.005 under
    /// ToEven prints "0.00", and a piastre the owner handed over is not a rounding
    /// convention. InvariantCulture, not the current culture: nothing in this app
    /// sets a culture at startup, so the default on an Arabic Windows renders
    /// Arabic-Indic digits, and the owner's rule is Latin digits on every surface.
    /// </summary>
    public static class MoneyText
    {
        /// <summary>Two decimals, halves away from zero - the rounding the display rule assumes.</summary>
        public static decimal Round(decimal v)
        {
            return Math.Round(v, 2, MidpointRounding.AwayFromZero);
        }

        /// <summary>"25" for a whole amount, "12.50" for one carrying piastres. Latin digits, never padded.</summary>
        public static string Money(decimal v)
        {
            var r = Round(v);
            return r == decimal.Truncate(r)
                ? r.ToString("0", CultureInfo.InvariantCulture)
                : r.ToString("0.00", CultureInfo.InvariantCulture);
        }

        /// <summary>The same figure with the currency mark, for the screens that show one.</summary>
        public static string MoneyWithCurrency(decimal v)
        {
            return Money(v) + " ج.م";
        }

        /// <summary>
        /// Read a figure the way <see cref="Money"/> writes one.
        ///
        /// The defect this closes: the two editable boxes this app prefills are filled with
        /// Money - invariant, "12.50" - and were read back with decimal.TryParse(text, out v),
        /// which uses the current culture. On a Windows whose decimal separator is a comma
        /// (de, fr, ru, tr) "." is that culture's GROUP separator, so "12.50" reads as 1250.00:
        /// a 12.50 discount became a 1250.00 discount, and a 12.50 price change was queued to
        /// the outbox as 1250. Before the display rule those prefills were ToString("0.##") in
        /// the current culture, so print and parse agreed; making the print invariant is what
        /// opened it.
        ///
        /// Invariant, and the group separator is NOT allowed: "12.50" is 12.50 on every
        /// machine, and "12,5" is refused rather than read as 125. A refusal the cashier sees
        /// is a correction; a silent factor of ten is a wrong bill.
        /// </summary>
        public static bool TryParse(string text, out decimal value)
        {
            return decimal.TryParse((text ?? "").Trim(),
                NumberStyles.AllowDecimalPoint | NumberStyles.AllowLeadingSign,
                CultureInfo.InvariantCulture, out value);
        }
    }
}
