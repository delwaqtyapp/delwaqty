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

        /// <summary>
        /// The products this board cannot show because nobody counted them: Stock is null,
        /// which the schema defines as untracked and which 1239 gives to the merchant to
        /// switch on. They are NOT out of stock - an untracked item sells freely and the till
        /// knows nothing about its shelf - so putting them in the reorder list would send the
        /// merchant to buy goods he may already have.
        ///
        /// They used to disappear without a word. An import with a blank count creates exactly
        /// these (a blank cell on a new row means "not counted", never zero), so a shop that
        /// imported a sheet at night could have a dozen products in its catalogue and none of
        /// them on this board, with nothing anywhere saying why. This is the line that says
        /// why, with a count and a way to act on it.
        /// </summary>
        public sealed class Untracked
        {
            public List<RetailProduct> Products;
            /// <summary>The sentence the board shows, or null when there is nothing to say.</summary>
            public string Sentence;
            public int Count { get { return Products == null ? 0 : Products.Count; } }
        }

        /// <summary>
        /// The untracked products and the one line that names them. The sentence says what it
        /// is and that it is a choice, in that order: a merchant who reads it as an error goes
        /// looking for what he broke, and he broke nothing.
        /// </summary>
        public static Untracked UntrackedProducts(IEnumerable<RetailProduct> products)
        {
            var list = (products ?? Enumerable.Empty<RetailProduct>())
                .Where(p => p != null && !p.Stock.HasValue)
                .OrderBy(DisplayName, StringComparer.Ordinal)
                .ToList();
            return new Untracked { Products = list, Sentence = UntrackedSentence(list.Count) };
        }

        /// <summary>
        /// The line for a count, or null for none. "مش بنتبع مخزونها" is a choice, not a fault -
        /// 1239 makes the merchant the owner of that switch - and the last clause says how to
        /// reverse it, because a line that only states a number is a notice he cannot act on.
        /// </summary>
        public static string UntrackedSentence(int count)
        {
            if (count <= 0) return null;
            if (count == 1)
                return "صنف واحد مش بنتبع مخزونه، فمش ظاهر في القائمة. ده اختيار مش خطأ، "
                     + "وتقدر تبدأ تتبعه في أي وقت من شاشة الأصناف.";
            return count + " صنف مش بنتبع مخزونهم، فمش ظاهرين في القائمة. ده اختيار مش خطأ، "
                 + "وتقدر تبدأ تتبعهم في أي وقت من شاشة الأصناف.";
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
