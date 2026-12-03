using System;

namespace Delwaqty.Pos.Core.Sales
{
    public enum HeaderKind
    {
        /// <summary>The Delwaqty logo above the receipt (the default).</summary>
        Delwaqty,
        /// <summary>The shop's own uploaded logo, same place and size as the Delwaqty one.</summary>
        Own,
        /// <summary>No image: the shop name alone, enlarged, on the first line.</summary>
        None,
    }

    /// <summary>
    /// The receipt header is the merchant's choice (671): one setting, three values.
    /// Nothing here guesses past that. An unknown or missing value is the default
    /// is auto (the shop's own logo if it has one, else Delwaqty), 'own' with no logo
    /// file falls back to Delwaqty, an explicit 'delwaqty' wins over an uploaded logo,
    /// and 'none' NEVER falls back to a logo.
    /// </summary>
    public static class ReceiptHeader
    {
        public const string Delwaqty = "delwaqty";
        public const string Own = "own";
        public const string None = "none";

        /// <summary>One of the three values, or null when none was chosen (auto).</summary>
        public static string Chosen(string mode)
        {
            var m = (mode ?? "").Trim().ToLowerInvariant();
            return m == Delwaqty || m == Own || m == None ? m : null;
        }

        /// <summary>The value to send to the server: one of the three, delwaqty for anything else.</summary>
        public static string Normalize(string mode)
        {
            return Chosen(mode) ?? Delwaqty;
        }

        /// <summary>
        /// What the settings dialog shows selected. Not chosen (auto) shows what the receipt
        /// really prints: own when the shop has a logo, else delwaqty, so pressing Save
        /// without touching anything never drops an uploaded logo.
        /// </summary>
        public static string Preselect(string mode, bool hasOwnLogo)
        {
            return Chosen(mode) ?? (hasOwnLogo ? Own : Delwaqty);
        }

        public static HeaderKind Resolve(string mode, bool ownLogoFileExists)
        {
            // Not chosen = auto: the shop's own logo when it has one, else Delwaqty's.
            switch (Chosen(mode))
            {
                case None: return HeaderKind.None;
                case Delwaqty: return HeaderKind.Delwaqty;
                default: return ownLogoFileExists ? HeaderKind.Own : HeaderKind.Delwaqty;
            }
        }

        /// <summary>
        /// Splits the printed text into its first line (the shop name) and the rest, so
        /// the 'none' header can draw the name larger. The text itself is unchanged.
        /// </summary>
        public static void SplitFirstLine(string receipt, out string first, out string rest)
        {
            var text = receipt ?? "";
            var i = text.IndexOf('\n');
            if (i < 0) { first = text.Trim(); rest = ""; return; }
            first = text.Substring(0, i).Trim();
            rest = text.Substring(i + 1);
        }
    }
}
