using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// Builds the plain-text receipt (80mm thermal, ~42 columns) for a closed
    /// sale. Pure function: same input, same receipt, so tests pin the format.
    /// Arabic labels; amounts right-aligned in Latin digits (what Egyptian
    /// thermal printers render reliably).
    /// </summary>
    public static class ReceiptBuilder
    {
        public const int Width = 42;

        /// <summary>The line the owner asked for at the bottom of every receipt.</summary>
        public const string FooterLine = "تم بواسطة كاشير دلوقتي";

        /// <summary>Support and purchase line under the footer (owner, Dec 3 18:59). The number is the one platform support number, shown only in the cashier.</summary>
        public const string SupportLine = "للدعم والشراء: 01555570885";

        public sealed class Context
        {
            public string StoreName;
            public string StorePhone;
            public string StoreAddress;
            public string SaleId;            // short reference (op id prefix)
            public DateTimeOffset When;
            public string CustomerName;      // for deferred sales
            public string CashierNote;
            public string SellerTitle;       // مدير / مشرف / أستاذ - see SellerLabel
            public string SellerName;        // the person at the till
            public string DeviceName;        // the till the sale was rung on (owner decision)
        }

        public static string MethodLabel(string method)
        {
            switch (method)
            {
                case "cash": return "نقدي";
                case "instapay": return "انستاباي";
                case "vodafone_cash": return "فودافون كاش";
                case "card": return "بطاقة";
                case "deferred": return "آجل";
                default: return method;
            }
        }

        public static string Build(Context ctx, SaleBuilder sale)
        {
            var sb = new StringBuilder();
            sb.AppendLine(Center(ctx.StoreName ?? "دلوقتي"));
            if (!string.IsNullOrWhiteSpace(ctx.StoreAddress)) sb.AppendLine(Center(ctx.StoreAddress));
            if (!string.IsNullOrWhiteSpace(ctx.StorePhone)) sb.AppendLine(Center("ت: " + ctx.StorePhone));
            sb.AppendLine(Line('-'));
            sb.AppendLine("فاتورة بيع" + (ctx.SaleId != null ? "  #" + ctx.SaleId : ""));
            var seller = SellerLabel.Format(ctx.SellerTitle, ctx.SellerName);
            if (seller != null) sb.AppendLine(seller);
            sb.AppendLine(ctx.When.ToLocalTime().ToString("yyyy/MM/dd  hh:mm tt", CultureInfo.InvariantCulture));
            if (!string.IsNullOrWhiteSpace(ctx.DeviceName)) sb.AppendLine("الجهاز: " + ctx.DeviceName.Trim());
            if (!string.IsNullOrWhiteSpace(ctx.CustomerName)) sb.AppendLine("العميل: " + ctx.CustomerName);
            sb.AppendLine(Line('-'));
            sb.AppendLine(Pad("الصنف", "كمية", "سعر", "قيمة"));
            sb.AppendLine(Line('-'));
            foreach (var l in sale.Lines)
            {
                sb.AppendLine(TrimTo(l.Name, Width));
                sb.AppendLine(Figures(QtyText(l), l.UnitPrice, l.Total));
            }
            sb.AppendLine(Line('-'));
            sb.AppendLine(RowTotal("الإجمالي قبل الخصم", sale.Subtotal));
            if (sale.DiscountAmount > 0) sb.AppendLine(RowTotal("الخصم", -sale.DiscountAmount));
            sb.AppendLine(RowTotal("الإجمالي المستحق", sale.Total));
            foreach (var p in sale.Payments)
            {
                sb.AppendLine(RowTotal(MethodLabel(p.Method), p.Amount));
                if (!string.IsNullOrWhiteSpace(p.DroppedTransferRef))
                    sb.AppendLine("رقم عملية غير مألوف (لم يُرسل): " + p.DroppedTransferRef.Trim());
            }
            if (sale.DeferredAmount > 0.001m)
                sb.AppendLine(RowTotal("متبقي آجل", sale.DeferredAmount));
            if (!string.IsNullOrWhiteSpace(ctx.CashierNote)) sb.AppendLine(ctx.CashierNote);
            sb.AppendLine(Line('='));
            sb.AppendLine(Center("شكراً لتعاملكم معنا"));
            sb.AppendLine(Center(FooterLine));
            sb.AppendLine(Center(SupportLine));
            return sb.ToString();
        }

        private static string Fmt(decimal v)
        {
            return MoneyText.Money(v);
        }

        /// <summary>
        /// The quantity cell. A weight line names its unit beside the figure - "0.75 كجم" - because
        /// 0.75 alone reads as three quarters of a piece, and the slip is the only thing the customer
        /// keeps. A counted line stays a bare number, exactly as before.
        ///
        /// The unit comes from the line (SaleLine.Unit), which carries the product's own unit; a line
        /// the till invented carries none, and then the till's own reading of the quantity decides -
        /// a fractional ring means measured, which is how a quick line typed as 0.5 was already
        /// treated. The receipt is still a pure function of the sale: nothing here reads the cache.
        /// </summary>
        private static string QtyText(SaleLine l)
        {
            var q = QtyNumber(l.Qty);
            var label = UnitLabel(l.Unit, l.IsWeightBased);
            return label == null ? q : q + " " + label;
        }

        /// <summary>
        /// The unit a line prints, or null when it prints none.
        ///
        /// The product's own unit wins when the line carries one: a litre of oil prints لتر and a kilo
        /// of meat prints كجم, and neither is guessed from the quantity. A line with no unit - a quick
        /// line the till invented, which the cashier typed as a weight - keeps the old fallback so a
        /// measured line still names what it is. A counted unit (piece, pack) prints nothing at all,
        /// which is the shape every receipt had before this change.
        /// </summary>
        private static string UnitLabel(string unit, bool weightBased)
        {
            switch ((unit ?? "").Trim().ToLowerInvariant())
            {
                case "kg": return "كجم";
                case "g": return "جم";
                case "litre": return "لتر";
                case "piece":
                case "pack": return null;
            }
            return weightBased ? WeightLabel : null;
        }

        /// <summary>The unit label a measured line prints. Arabic, because the slip is Arabic.</summary>
        public const string WeightLabel = "كجم";

        /// <summary>
        /// Up to three decimals, invariant, no padding: 0.75 prints "0.75", 2 prints "2", 0.005
        /// prints "0.005". Not MoneyText.Money, which rounds to two - a weight is not money, and the
        /// column that holds it is numeric(12,3) since 1423.
        /// </summary>
        private static string QtyNumber(decimal v)
        {
            return v == decimal.Truncate(v)
                ? v.ToString("0", CultureInfo.InvariantCulture)
                : v.ToString("0.###", CultureInfo.InvariantCulture);
        }

        private static string RowTotal(string label, decimal amount)
        {
            var value = Fmt(amount);
            var spaces = Width - DisplayLen(label) - value.Length;
            return label + (spaces > 1 ? new string(' ', spaces) : " ") + value;
        }

        // Column widths, and why these numbers: the row has to fit Width (42) WITH the
        // three-space indent the item row carries, and a money column must never be the
        // thing that gets trimmed. Nine characters holds 999999.99, so 16 + 8 + 9 + 9 = 42
        // exactly, and the name column - which no item row uses, because the product name
        // is printed on its own line above the columns - is what absorbs the indent.
        //
        // The quantity column is 8 and not 6 because a measured line carries its unit in it:
        // "0.75 كجم" is 8 characters - four for the figure, one space, three for the label - and 6
        // trimmed the label to "0.75 ك". A three-decimal figure is 9 and does not fit even here, which
        // is why the figures are laid out by Figures() rather than by these widths alone: the width is
        // where the columns start, not a promise that a cell can never be wider.
        private const int NameWidth = 16;
        private const int QtyWidth = 8;
        /// <summary>The indent every figure row carries, and the floor <see cref="Figures"/> keeps
        /// for it when it hands the rest of the room to the quantity.</summary>
        private const int MinIndent = 3;
        private const int PriceWidth = 9;
        private const int TotalWidth = 9;

        /// <summary>
        /// One item's figures: the quantity, the price and the line total.
        ///
        /// The money block is fixed width and is built FIRST, from the right, so an amount is never the
        /// thing that gets cut. The row used to be built left to right and finished with
        /// TrimTo(row, Width), and PadLeft hands back an over-long cell unchanged: a 100.5 kg line at
        /// 340.55 therefore printed "34225.2" - the last digit of the money, gone, on the customer's
        /// paper. A three-decimal quantity made that reachable at a hundredweight instead of a thousand.
        ///
        /// Now the quantity takes its room out of the indent, and a quantity too wide to share the row
        /// at all goes on its own line, whole, above the figures. Every line stays inside Width, and the
        /// last character of the row is always the last digit of the amount.
        /// </summary>
        private static string Figures(string qty, decimal price, decimal total)
        {
            qty = qty ?? "";
            var money = PadLeft(Fmt(price), PriceWidth) + PadLeft(Fmt(total), TotalWidth);
            // Clamped: a price or a total wider than the receipt cannot leave the indent negative, and
            // the money block is what the clamp protects.
            var room = Math.Max(MinIndent, Width - money.Length);
            if (qty.Length > room - MinIndent)
            {
                return PadLeft(TrimTo(qty, Width), Width) + Environment.NewLine +
                       new string(' ', room) + money;
            }
            return new string(' ', room - qty.Length) + qty + money;
        }

        /// <summary>
        /// The header row only. It is the one caller left, because a header is fixed text whose cells
        /// are all short - the item rows go through <see cref="Figures"/>, which cannot truncate an
        /// amount. Do not move a figure row back onto this.
        /// </summary>
        private static string Pad(string a, string b, string c, string d)
        {
            var s = TrimTo(a, NameWidth);
            s = s.PadRight(NameWidth);
            s += PadLeft(b, QtyWidth) + PadLeft(c, PriceWidth) + PadLeft(d, TotalWidth);
            return TrimTo(s, Width);
        }

        private static string PadLeft(string s, int w)
        {
            return s.Length >= w ? s : new string(' ', w - s.Length) + s;
        }

        private static string TrimTo(string s, int w)
        {
            if (s == null) return "";
            return s.Length <= w ? s : s.Substring(0, w);
        }

        private static int DisplayLen(string s)
        {
            return s == null ? 0 : s.Length;
        }

        private static string Center(string s)
        {
            if (s == null) return "";
            if (s.Length >= Width) return s;
            var pad = (Width - s.Length) / 2;
            return new string(' ', pad) + s;
        }

        private static string Line(char c)
        {
            return new string(c, Width);
        }
    }
}
