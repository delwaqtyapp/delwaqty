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
        /// The one way this app reads money. Explicit culture, explicit character set, and
        /// ambiguous input REFUSED rather than interpreted.
        ///
        /// Why it exists: every money prompt in the till used to parse with a bare
        /// decimal.TryParse(text, out v), which is NumberStyles.Number in the MACHINE's
        /// culture, while this class formats with InvariantCulture. On a till whose Windows
        /// uses a comma decimal separator, the "12.50" this class wrote was read back as
        /// 1250 - a 100x price change queued to the merchant's catalog, a 100x quantity on a
        /// weight sale, a 2.5% bulk price rise applied as 25%, and, in PullApplier, a price
        /// PULLED FROM THE SERVER arriving 100x wrong.
        ///
        /// AllowLeadingSign | AllowDecimalPoint only: no thousands separators, no exponent,
        /// no currency mark, no spaces. A comma is refused by name rather than guessed at,
        /// because "12,50" is 12.5 on one machine and 1250 on another and the till cannot
        /// know which the cashier meant. Arabic-Indic digits are refused too, since the
        /// parse is invariant and accepting them by some other route would be a second
        /// number format in the app. The caller shows one Arabic sentence saying what to
        /// type, and that sentence is the whole remedy - never a guess.
        /// </summary>
        public static bool TryParse(string text, out decimal value)
        {
            value = 0m;
            if (text == null) return false;
            var s = text.Trim();
            if (s.Length == 0) return false;
            var dots = 0;
            for (var i = 0; i < s.Length; i++)
            {
                var c = s[i];
                if (c == '.') { dots++; if (dots > 1) return false; continue; }
                if (c >= '0' && c <= '9') continue;
                if ((c == '-' || c == '+') && i == 0) continue;
                return false;
            }
            return decimal.TryParse(s, NumberStyles.AllowLeadingSign | NumberStyles.AllowDecimalPoint,
                CultureInfo.InvariantCulture, out value);
        }
    }
}
