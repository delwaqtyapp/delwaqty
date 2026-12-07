using System;
using System.Globalization;
using System.Text;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Core.Catalog.Import
{
    /// <summary>
    /// The cell rules the importer applies before anything is read as a number.
    ///
    /// Arabic-Indic digits are what an Arabic keyboard and an Arabic Excel produce, so a
    /// price typed ٢٦٫٥٠ is the same price as 26.50 and has to import as one. The comma is
    /// deliberately NOT a decimal separator and NOT a thousands separator: "1,200" read as
    /// 1.2 would be a thousand-fold price error on a shelf, so a cell carrying a comma is
    /// refused as not-a-number and the merchant is told to use the dot.
    /// </summary>
    public static class CatalogImportText
    {
        /// <summary>Trim, and fold the spaces Excel leaves behind (non-breaking, BOM).</summary>
        public static string Trim(string raw)
        {
            if (raw == null) return null;
            var s = raw.Replace('\u00A0', ' ').Replace('\uFEFF', ' ').Trim();
            return s.Length == 0 ? null : s;
        }

        /// <summary>Arabic-Indic and Persian digits to ASCII, and the Arabic separators with them.</summary>
        public static string AsciiDigits(string raw)
        {
            if (raw == null) return null;
            var sb = new StringBuilder(raw.Length);
            foreach (var ch in raw)
            {
                if (ch >= '\u0660' && ch <= '\u0669') sb.Append((char)('0' + (ch - '\u0660')));
                else if (ch >= '\u06F0' && ch <= '\u06F9') sb.Append((char)('0' + (ch - '\u06F0')));
                else if (ch == '\u066B') sb.Append('.');
                else if (ch == '\u066C') sb.Append(',');
                else sb.Append(ch);
            }
            return sb.ToString();
        }

        /// <summary>A decimal with the dot as its only separator, or false.</summary>
        public static bool TryDecimal(string raw, out decimal value)
        {
            value = 0m;
            var s = Trim(AsciiDigits(raw));
            if (s == null) return false;
            if (s.IndexOf(',') >= 0) return false;
            return decimal.TryParse(s,
                NumberStyles.AllowLeadingSign | NumberStyles.AllowDecimalPoint,
                CultureInfo.InvariantCulture, out value);
        }

        /// <summary>1/0, and true/false because a spreadsheet turns them into either.</summary>
        public static bool TryFlag(string raw, out bool value)
        {
            value = false;
            var s = Trim(AsciiDigits(raw));
            if (s == null) return false;
            if (s == "1") { value = true; return true; }
            if (s == "0") { value = false; return true; }
            if (string.Equals(s, "true", StringComparison.OrdinalIgnoreCase)) { value = true; return true; }
            if (string.Equals(s, "false", StringComparison.OrdinalIgnoreCase)) { value = false; return true; }
            return false;
        }

        /// <summary>
        /// Barcodes are canonicalized the way ProductCreator and the server trigger (400)
        /// do it - trimmed, empty becomes null - with two additions the server never sees:
        /// Arabic-Indic digits become ASCII, and spaces inside are dropped. A barcode is
        /// digits a scanner reads; a space in the middle of one is a phone keyboard, not a
        /// different product, and keeping it would import the row as a second item.
        /// </summary>
        public static string CanonicalBarcode(string raw)
        {
            var s = Trim(AsciiDigits(raw));
            if (s == null) return null;
            var sb = new StringBuilder(s.Length);
            foreach (var ch in s)
            {
                if (!char.IsWhiteSpace(ch)) sb.Append(ch);
            }
            return sb.Length == 0 ? null : sb.ToString();
        }

        /// <summary>The key two names are compared by: the same folding the till searches with.</summary>
        public static string NameKey(string name)
        {
            return ArabicNormalizer.Normalize(Trim(name));
        }

        /// <summary>A number the way a merchant wrote it, for a reason he has to read.</summary>
        public static string Number(decimal value)
        {
            return value.ToString("0.###", CultureInfo.InvariantCulture);
        }
    }
}
