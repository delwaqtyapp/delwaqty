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
            public string InvoiceNo;         // the shop's daily number (yyyyMMdd-NNN)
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
            if (!string.IsNullOrWhiteSpace(ctx.InvoiceNo))
            {
                // The shop's own daily sequence: what a customer, an auditor or a
                // phone call about a sale actually refers to. The op-id prefix stays
                // as "مرجع" because support uses it to find the row.
                sb.AppendLine("فاتورة بيع  رقم " + ctx.InvoiceNo.Trim());
                if (ctx.SaleId != null) sb.AppendLine("مرجع: " + ctx.SaleId);
            }
            else
            {
                sb.AppendLine("فاتورة بيع" + (ctx.SaleId != null ? "  #" + ctx.SaleId : ""));
            }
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
                sb.AppendLine(Pad("   ", Fmt(l.Qty), Fmt(l.UnitPrice), Fmt(l.Total)));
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
