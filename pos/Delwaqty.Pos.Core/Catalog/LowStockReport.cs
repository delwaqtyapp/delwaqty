using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Core.Catalog
{
    /// <summary>
    /// The reorder list ("قائمة النواقص"): every tracked, available product at or below the
    /// shop's alert threshold, out-of-stock first. Read-only over the local catalogue, so it
    /// works offline and never touches money or the server.
    ///
    /// Two exclusions are the point, not details:
    /// - Untracked products (Stock == null) never appear. An item published with no count is
    ///   untracked, not a tracked zero; listing it as "out of stock" would send the merchant
    ///   to reorder goods the till knows nothing about.
    /// - Unavailable products never appear: the shop hid them on purpose, and a reorder list
    ///   that resurrects hidden goods is noise the merchant learns to ignore.
    /// </summary>
    public static class LowStockReport
    {
        /// <summary>
        /// The largest alert threshold a shop can type, in stock units. A million
        /// units is far past any real shelf; past it the text is a typo (or a
        /// pasted number), and refusing it visibly beats letting Build compute
        /// threshold * 2 on a value near decimal.MaxValue and throw
        /// OverflowException in the window instead of showing the refusal.
        /// </summary>
        public const decimal MaxThreshold = 1000000m;

        public sealed class Row
        {
            public RetailProduct Product;
            public decimal Stock;
            public bool IsOut { get { return Stock <= 0m; } }
            /// <summary>Enough to bring the shelf back to twice the threshold; at least one
            /// unit, so a zero threshold never suggests ordering zero of an out-of-stock item.</summary>
            public decimal SuggestedQty;
        }

        /// <summary>
        /// How many products the list cannot speak for: available, and carrying no stock count at all.
        ///
        /// The exclusion is deliberate - an item published with no count is untracked, not a tracked zero -
        /// but a merchant reading a short list has no way to know the list is short. That silence is what
        /// this number closes: an imported product with a blank stock cell sits in the catalogue and
        /// nowhere on this board, and until now nothing said so. Unavailable products are not counted
        /// here: the shop hid those on purpose, and that is a different sentence.
        /// </summary>
        public static int UntrackedCount(IEnumerable<RetailProduct> products)
        {
            return (products ?? Enumerable.Empty<RetailProduct>())
                .Count(p => p != null && p.Available && !p.Stock.HasValue);
        }

        public static List<Row> Build(IEnumerable<RetailProduct> products, decimal threshold)
        {
            if (threshold < 0m) threshold = 0m;
            // Defence for direct callers: TryParseThreshold already refuses
            // anything past the cap, but Build must never overflow on its own.
            if (threshold > MaxThreshold) threshold = MaxThreshold;
            return (products ?? Enumerable.Empty<RetailProduct>())
                .Where(p => p != null && p.Available && p.Stock.HasValue && p.Stock.Value <= threshold)
                .Select(p => new Row
                {
                    Product = p,
                    Stock = p.Stock.Value,
                    SuggestedQty = Suggested(threshold, p.Stock.Value),
                })
                .OrderBy(r => r.Stock)
                .ThenBy(r => DisplayName(r.Product), StringComparer.Ordinal)
                .ToList();
        }

        private static decimal Suggested(decimal threshold, decimal stock)
        {
            // threshold is already capped by Build; floor an absurd negative
            // stock too, so threshold * 2 - stock cannot overflow either way.
            if (stock < -MaxThreshold) stock = -MaxThreshold;
            return Math.Max(1m, threshold * 2m - stock);
        }

        /// <summary>
        /// Read the alert threshold the merchant typed. MoneyText.TryParse is the one
        /// reader: it refuses a comma instead of reading it as a thousands separator,
        /// so "2,5" is a visible refusal, never a silent 25 (and "12,5" never 125) -
        /// the same factor-of-ten defect MoneyText exists to close. Unreadable, blank
        /// or negative input returns false, and so does anything past
        /// MaxThreshold; the caller must say so and keep showing
        /// the previous list, never fall back to a default the merchant did not type.
        /// </summary>
        public static bool TryParseThreshold(string text, out decimal threshold)
        {
            threshold = 0m;
            decimal v;
            if (!MoneyText.TryParse(text, out v) || v < 0m || v > MaxThreshold) return false;
            threshold = v;
            return true;
        }

        public static string DisplayName(RetailProduct p)
        {
            if (p == null) return "";
            if (!string.IsNullOrWhiteSpace(p.NameAr)) return p.NameAr.Trim();
            return (p.Name ?? "").Trim();
        }

        /// <summary>Quantity the way a merchant writes it: whole when whole, Latin digits.</summary>
        public static string Qty(decimal v)
        {
            var r = Math.Round(v, 3, MidpointRounding.AwayFromZero);
            return r.ToString("0.###", CultureInfo.InvariantCulture);
        }

        /// <summary>
        /// The list as plain Arabic text the merchant pastes to the supplier (WhatsApp or
        /// print). An empty list says so in words instead of producing a blank order.
        /// </summary>
        public static string ToSupplierText(IEnumerable<Row> rows, string shopName, string dateText)
        {
            var list = (rows ?? Enumerable.Empty<Row>()).ToList();
            var sb = new StringBuilder();
            sb.Append("طلب بضاعة");
            if (!string.IsNullOrWhiteSpace(shopName)) sb.Append(" — ").Append(shopName.Trim());
            if (!string.IsNullOrWhiteSpace(dateText)) sb.Append(" — ").Append(dateText.Trim());
            sb.AppendLine();
            if (list.Count == 0)
            {
                sb.AppendLine("لا توجد نواقص: كل الأصناف المتتبعة فوق حد التنبيه.");
                return sb.ToString().TrimEnd();
            }
            for (int i = 0; i < list.Count; i++)
            {
                var r = list[i];
                sb.Append(i + 1).Append(". ").Append(DisplayName(r.Product));
                sb.Append(" — المطلوب: ").Append(Qty(r.SuggestedQty));
                if (!string.IsNullOrWhiteSpace(r.Product.Unit) && r.Product.Unit != "piece")
                    sb.Append(' ').Append(UnitLabel(r.Product.Unit));
                sb.Append(r.IsOut ? " (نافد)" : " (المتبقي: " + Qty(r.Stock) + ")");
                sb.AppendLine();
            }
            return sb.ToString().TrimEnd();
        }

        private static string UnitLabel(string unit)
        {
            switch (unit)
            {
                case "kg": return "كيلو";
                case "g": return "جرام";
                case "litre": return "لتر";
                case "pack": return "عبوة";
                default: return unit;
            }
        }
    }
}
