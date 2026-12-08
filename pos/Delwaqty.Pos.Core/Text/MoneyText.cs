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

        /// <summary>
        /// Reads an amount back out of text. MOVE, NOT FIX: this body is exactly what
        /// every money box did before it had a name - the current culture's parser, and
        /// a trim - so the behaviour is unchanged by this commit and the test that goes
        /// with it fails against the defect rather than against a refactor. The fix and
        /// the rule it enforces land in the next commit, and the rule belongs in this
        /// comment because this is where the next person adds a box.
        /// </summary>
        public static bool TryParse(string text, out decimal value)
        {
            return decimal.TryParse((text ?? string.Empty).Trim(), out value);
        }

        /// <summary>The same figure with the currency mark, for the screens that show one.</summary>
        public static string MoneyWithCurrency(decimal v)
        {
            return Money(v) + " ج.م";
        }
    }
}
