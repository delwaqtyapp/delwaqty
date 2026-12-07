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
                var qty = Fmt(l.Qty);
                var unit = Fmt(l.UnitPrice);
                var total = Fmt(l.Total);
                var moneyWidth = Math.Max(qty.Length, QtyWidth)
                               + Math.Max(unit.Length, PriceWidth)
                               + Math.Max(total.Length, TotalWidth);
                if (moneyWidth > Width)
                {
                    // An absurd line - a seven-figure quantity by weight, say. The three
                    // money columns cannot share a 42-column row, and a wrapped number is
                    // two numbers to whoever reads it, so the quantity and the unit price
                    // go on the line above and the line total prints alone, right-aligned.
                    // The amount is then whole on one line and nothing is ever trimmed:
                    // a merchant who has taken money always gets a receipt, and never one
                    // that misstates what was taken.
                    sb.AppendLine(Pad("   ", qty, unit, ""));
                    sb.AppendLine(RightAlign(total, Width));
                }
                else
                {
                    sb.AppendLine(Pad("   ", qty, unit, total));
                }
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
            // MUTATION (throwaway, reverted in the next commit): format with the machine
            // culture. If the receipt test does not go red on this, it does not bite.
            var r = decimal.Round(v, 2, MidpointRounding.AwayFromZero);
            return r == decimal.Truncate(r)
                ? r.ToString("0", CultureInfo.CurrentCulture)
                : r.ToString("0.00", CultureInfo.CurrentCulture);
        }

        private static string RowTotal(string label, decimal amount)
        {
            var value = Fmt(amount);
            var spaces = Width - DisplayLen(label) - value.Length;
            return label + (spaces > 1 ? new string(' ', spaces) : " ") + value;
        }

        // Column widths, and why these numbers: the row has to fit Width (42) WITH the
        // three-space indent the item row carries, and a money column must never be the
        // thing that gets trimmed. Nine characters holds 999999.99, so 18 + 6 + 9 + 9 = 42
        // exactly, and the name column - which no item row uses, because the product name
        // is printed on its own line above the columns - is what absorbs the indent.
        private const int NameWidth = 18;
        private const int QtyWidth = 6;
        private const int PriceWidth = 9;
        private const int TotalWidth = 9;

        /// <summary>
        /// The row layout. The three money columns keep their natural width - a column that
        /// grows pushes the NAME column narrow, never the other way round - because a
        /// trimmed money column is a wrong amount on a receipt the customer has already
        /// paid. With the widths above and ordinary figures the row is exactly Width; a
        /// longer quantity or price shrinks the name column, which on an item row is only
        /// the three-space indent. When the money alone will not fit, the item row prints in
        /// the three-line shape above instead of trimming.
        ///
        /// This replaces a Pad that built 42 columns and then TrimTo(s, Width) - which cut
        /// from the END, and the end is the total column. A quantity of 1000.5 prints as
        /// "1000.50", one character wider than its column, and the row's last character was
        /// the last digit of the money: 10005 printed as 1000.
        /// </summary>
        private static string Pad(string a, string b, string c, string d)
        {
            var money = PadLeft(b, QtyWidth) + PadLeft(c, PriceWidth) + PadLeft(d, TotalWidth);
            var nameWidth = Width - money.Length;
            if (nameWidth < 0) nameWidth = 0;
            return TrimTo(a, nameWidth).PadRight(nameWidth) + money;
        }

        /// <summary>Right-align without the truncation PadLeft would not do anyway.</summary>
        private static string RightAlign(string s, int w)
        {
            if (s == null) return "";
            return s.Length >= w ? s : new string(' ', w - s.Length) + s;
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
