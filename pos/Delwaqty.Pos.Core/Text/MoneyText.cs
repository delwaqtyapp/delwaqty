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
        /// Reads an amount a person typed, or one this app wrote into a box it will read
        /// back. THE RULE FOR EVERY BOX THAT TAKES AN AMOUNT, and it lives here because
        /// this is where the next person adds one:
        ///
        ///   one optional separator, at most two digits after it, no grouping.
        ///
        /// "12.50" and "12,50" both read 12.50, on a Windows whose decimal separator is a
        /// dot and on one where it is a comma. That is the whole point: a box is prefilled
        /// from <see cref="Money"/>, which writes a dot, and then typed over with whatever
        /// separator the keyboard offers, so both have to mean the same thing. The culture
        /// is deliberately not consulted - a parse that asks the machine is a parse that
        /// gives two answers to the same keystrokes.
        ///
        /// "1,234" is REFUSED rather than guessed. It is 1234 to a comma-decimal reader and
        /// 1.234 to a dot-decimal one, the two readings differ by a factor of a thousand,
        /// and no screen can tell them apart afterwards. A cashier who means 1234 types
        /// 1234, which reads the same everywhere. More than two decimals is refused for the
        /// same reason: 12.505 is either a typo or a figure this app cannot print.
        ///
        /// A refusal the cashier can see beats a number that is silently a hundred times
        /// wrong, which is what a current-culture parse does to a box this app prefilled
        /// with a dot on a comma-decimal Windows: 12.50 read as 1250.00.
        /// </summary>
        public static bool TryParse(string text, out decimal value)
        {
            return TryParseWithDecimals(text, 2, out value);
        }

        /// <summary>
        /// Reads a quantity THE SERVER sent, not one a person typed. Three decimals, the same
        /// rules otherwise, and one difference: the ambiguous three-digit shape is allowed here,
        /// because the ambiguity is a human convention. A server writes 1.234 for a weight and
        /// never writes 1,234 for a thousand, so refusing it here would drop a real figure - and
        /// a dropped stock number is a stale stock number.
        ///
        /// Two entry points rather than a flag at the call sites: the caller knows who produced
        /// the text, and a call site that has to remember which rule it wants is a call site that
        /// gets it wrong. Where a person types, <see cref="TryParseQuantity(string, out decimal, out string, bool)"/>
        /// is the one to call.
        /// </summary>
        public static bool TryParseServerQuantity(string text, out decimal value)
        {
            return TryParseWithDecimals(text, 3, out value, null, false);
        }

        /// <summary>
        /// Reads a QUANTITY a person typed, which is not money. A shop that sells by weight sells
        /// 0.125 kg, and the money parser's two decimals would refuse it - the same rules
        /// otherwise, because a quantity is typed into the same kind of box on the same keyboard:
        /// one optional separator, no grouping, Latin digits, no culture.
        ///
        /// Three decimals, and the refusal above three is deliberate for the same reason as the
        /// money parser's two: a fourth decimal is either a slip or a figure this app cannot
        /// print back to the cashier.
        ///
        /// One shape is refused here and not by the decimal cap: three digits after a single
        /// separator with one to three digits before it and no leading zero, because that is
        /// 1.234 to one reader and 1234 to another. The refusal is the behaviour of the entry
        /// point, not a mode a caller switches on, and it always comes with
        /// <paramref name="problem"/> - the overload that refused silently is gone, because the
        /// only callers it had were the two boxes, and a box that cannot say which number it
        /// refused words it as "enter a valid number" over a number that is valid.
        ///
        /// <paramref name="countedFirst"/> only orders the two readings: a box that knows it
        /// takes pieces leads with the pieces reading, so the likely one is the first one the
        /// cashier sees. It never picks for him. A box that does not know its product leaves the
        /// weight reading first.
        ///
        /// The one exception is named and separate:
        /// <see cref="TryParseServerQuantity(string, out decimal)"/> reads a figure the server
        /// sent, where the shape is not ambiguous.
        /// </summary>
        public static bool TryParseQuantity(string text, out decimal value, out string problem, bool countedFirst = false)
        {
            string why = null;
            var ok = TryParseWithDecimals(text, 3, out value, delegate (string p) { why = p; }, true, countedFirst);
            problem = why;
            return ok;
        }

        /// <summary>
        /// Arabic-Indic (U+0660-U+0669) and Extended Arabic-Indic (U+06F0-U+06F9) digits to ASCII.
        /// Digits only: a separator is a judgement this parser makes below, with a refusal when
        /// the reading is ambiguous, and a translation here would take that judgement away from it.
        /// </summary>
        private static string NormalizeDigits(string s)
        {
            var sb = new System.Text.StringBuilder(s.Length);
            foreach (var ch in s)
            {
                if (ch >= '\u0660' && ch <= '\u0669') sb.Append((char)('0' + (ch - '\u0660')));
                else if (ch >= '\u06F0' && ch <= '\u06F9') sb.Append((char)('0' + (ch - '\u06F0')));
                else sb.Append(ch);
            }
            return sb.ToString();
        }

        private static bool TryParseWithDecimals(string text, int maxDecimals, out decimal value,
            Action<string> ambiguous = null, bool humanNotation = true, bool countedFirst = false)
        {
            value = 0m;
            if (string.IsNullOrWhiteSpace(text)) return false;

            var s = text.Trim();
            // U+066B is the Arabic decimal separator; an Arabic keyboard offers it where a
            // Latin one offers ".". Arabic-Indic digits (U+0660-U+0669) and Extended
            // Arabic-Indic (U+06F0-U+06F9) are TRANSLATED to ASCII, not refused.
            //
            // This app's merchants are Egyptian and type on Arabic keyboards: ١٢٫٥ is what
            // the return amount box receives, and refusing it is a till that cannot take a
            // figure the cashier can plainly see on his own keyboard. The old normaliser in
            // ReturnMessages translated them and this file refused them, which is the same
            // rule written twice with two answers - the defect this file exists to end.
            //
            // The COMMA is still not translated. That was the old normaliser's real defect:
            // it mapped "," to "." before parsing, so "1,234" reached the parser as "1.234"
            // and was accepted, on the one screen where the number is money leaving the
            // drawer. Translating a separator here would resolve the ambiguity before the
            // parser below could refuse it, so the separator is left for it to judge.
            s = NormalizeDigits(s.Replace('\u066B', '.'));

            var dot = s.LastIndexOf('.');
            var comma = s.LastIndexOf(',');
            if (dot >= 0 && comma >= 0) return false;
            // Two of the SAME separator is never a number this app wrote: it is a second decimal
            // point, or a grouping this parser refuses to guess at. This check has to run BEFORE
            // the trailing-separator rule below, because that rule drops the separator and hands
            // what is left to decimal.TryParse - which read "12.505." as 12.505, past both the
            // decimal cap and the second-separator guard.
            if (dot >= 0 && dot != s.IndexOf('.')) return false;
            if (comma >= 0 && comma != s.IndexOf(',')) return false;
            var sep = dot >= 0 ? dot : comma;

            var digits = s;
            if (sep >= 0)
            {
                var fraction = s.Length - sep - 1;
                if (fraction == 0)
                {
                    // "12." is 12. A separator with nothing after it is a keystroke on the way to
                    // a number, not a different number, and refusing it had a real cost: a
                    // cashier who typed 12. and went straight to payment had the figure reverted
                    // to the previous discount instead of charged. The separator is dropped and
                    // the digits keep their place.
                    digits = s.Substring(0, sep);
                    sep = -1;
                }
                else if (fraction > maxDecimals) return false;
                else if (humanNotation && fraction == 3 && ReadsAsAGrouping(s.Substring(0, sep)))
                {
                    // Refused whether or not a callback was supplied: the callback only adds the
                    // message. A guard that runs only when a caller asks for it is a guard that is
                    // off at every call site that did not ask, and every quantity box in the till
                    // calls the two-argument form - so 1,234 read as 1.234 for the cashier while
                    // the three-argument form refused it.
                    if (ambiguous != null)
                    {
                        ambiguous(AmbiguousQuantityMessage(s.Substring(0, sep), s.Substring(sep + 1), countedFirst));
                    }
                    return false;
                }
                // The separator stays where it is and becomes a dot, so the digits keep
                // their place: removing it would turn 12,50 into 1250, which is the very
                // defect this function exists to stop.
                if (sep >= 0)
                {
                    digits = s.Substring(0, sep) + "." + s.Substring(sep + 1);
                    // A second separator is a typo or a thousands group this parser refuses to
                    // guess at: "12.50.1" must not quietly become 12.501.
                    if (digits.IndexOf('.') >= 0 && digits.IndexOf('.') != sep) return false;
                }
            }
            foreach (var ch in digits)
            {
                if (ch == '.' || ch == '-' || ch == '+') continue;
                // Latin digits only, spelled out rather than left to char.IsDigit: a figure
                // in Arabic-Indic digits is refused instead of being translated, because a
                // box this app prefilled shows Latin digits.
                if (ch < '0' || ch > '9') return false;
            }
            // AllowDecimalPoint is not optional here: AllowLeadingSign alone refuses "12.50"
            // outright, so every amount with piastres came back as a refusal and every caller
            // fell back to zero. Found by running the tests, not by reading the algorithm.
            return decimal.TryParse(digits,
                NumberStyles.AllowLeadingSign | NumberStyles.AllowDecimalPoint,
                CultureInfo.InvariantCulture, out value);
        }

        /// <summary>
        /// One to three digits before the separator with no leading zero: the shape a thousands
        /// group takes. A leading zero settles it, because no grouping starts with one, so "0,125"
        /// is a weight and reads.
        /// </summary>
        private static bool ReadsAsAGrouping(string whole)
        {
            return whole.Length >= 1 && whole.Length <= 3 && whole[0] != '0';
        }

        /// <summary>
        /// Both readings, and how to type each one so it stops being ambiguous. A refusal the
        /// cashier can act on, rather than "enter a valid quantity" over a number that is valid.
        /// </summary>
        private static string AmbiguousQuantityMessage(string whole, string fraction, bool countedFirst)
        {
            var weight = whole + "." + fraction;
            var pieces = whole + fraction;
            var head = "الرقم " + whole + "" + fraction + " ينقرأ بطريقتين: ";
            var tail = "اكتب " + pieces + " من غير الفاصلة لو قطع، أو " + weight + " لو وزن";
            // The caller's kind decides which reading comes first and nothing else. The cashier
            // sees both and chooses; the order only puts the likely one in front of him.
            return countedFirst
                ? head + pieces + " لو قطع، أو " + weight + " لو وزن. " + tail
                : head + weight + " لو وزن، أو " + pieces + " لو قطع. " + tail;
        }

        /// <summary>The same figure with the currency mark, for the screens that show one.</summary>
        public static string MoneyWithCurrency(decimal v)
        {
            return Money(v) + " ج.م";
        }
    }
}
