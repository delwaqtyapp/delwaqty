using System;
using System.Globalization;
using System.Text;
using Delwaqty.Pos.Core.Sales;

namespace Delwaqty.Pos.Core.Returns
{
    /// <summary>
    /// The paper for a return (856): its own document, not the sale receipt with a minus on it.
    /// Own title, own number series (م-N), the original sale reference, the returned lines, and
    /// how the money went back in the customer's terms. Every figure is the server's.
    /// </summary>
    public static class ReturnReceiptBuilder
    {
        public const string Title = "إيصال مرتجع";
        public const int Width = ReceiptBuilder.Width;

        public static string Build(string storeName, string storePhone, string storeAddress,
                                   string saleRef, DateTimeOffset when, ReturnResult r)
        {
            var sb = new StringBuilder();
            sb.AppendLine(Center(string.IsNullOrWhiteSpace(storeName) ? (r.ShopName ?? "دلوقتي") : storeName));
            if (!string.IsNullOrWhiteSpace(storeAddress)) sb.AppendLine(Center(storeAddress));
            if (!string.IsNullOrWhiteSpace(storePhone)) sb.AppendLine(Center("ت: " + storePhone));
            sb.AppendLine(new string('-', Width));
            sb.AppendLine(Title + "  #م-" + r.Number.ToString(CultureInfo.InvariantCulture));
            if (!string.IsNullOrWhiteSpace(saleRef)) sb.AppendLine("عن الفاتورة رقم: #" + saleRef);
            sb.AppendLine(when.ToLocalTime().ToString("yyyy/MM/dd  hh:mm tt", CultureInfo.InvariantCulture));
            if (!string.IsNullOrWhiteSpace(r.Reason)) sb.AppendLine("السبب: " + r.Reason.Trim());
            sb.AppendLine(new string('-', Width));
            sb.AppendLine("الصنف المرتجع".PadRight(28) + "كمية".PadLeft(6) + "قيمة".PadLeft(8));
            sb.AppendLine(new string('-', Width));
            foreach (var l in r.Lines)
            {
                sb.AppendLine(Trim(l.Name, Width));
                sb.AppendLine("   " + "".PadRight(25) + Fmt(l.Qty).PadLeft(6) + Fmt(l.Amount).PadLeft(8));
            }
            sb.AppendLine(new string('-', Width));
            sb.AppendLine(Row("إجمالي المرتجع", r.TotalRefund));
            if (r.TotalRefund == 0m)
            {
                // 1015: goods came back and no money moved. Saying "تم رد المبلغ كالتالي" over an
                // empty list would read as a refund of nothing, which is not what happened.
                sb.AppendLine("مرتجع أصناف بدون مبلغ: الأصناف رجعت للمخزون ولم يُدفع للعميل أي مبلغ.");
            }
            else
            {
                sb.AppendLine("تم رد المبلغ كالتالي:");
                if (r.RefundCash > 0m) sb.AppendLine(Row("  نقداً من الدرج", r.RefundCash));
                if (r.RefundDebt > 0m) sb.AppendLine(Row("  خصماً من مديونية العميل", r.RefundDebt));
                if (r.RefundOther > 0m) sb.AppendLine(Row("  يُرد خارج الدرج بنفس طريقة الدفع", r.RefundOther));
            }
            sb.AppendLine(new string('=', Width));
            sb.AppendLine(Center(ReceiptBuilder.FooterLine));
            sb.AppendLine(Center(ReceiptBuilder.SupportLine));
            return sb.ToString();
        }

        private static string Fmt(decimal v)
        {
            return v.ToString("0.##", CultureInfo.InvariantCulture);
        }

        private static string Row(string label, decimal amount)
        {
            var value = Fmt(amount);
            var spaces = Width - label.Length - value.Length;
            return label + (spaces > 1 ? new string(' ', spaces) : " ") + value;
        }

        private static string Trim(string s, int w)
        {
            if (s == null) return "";
            return s.Length <= w ? s : s.Substring(0, w);
        }

        private static string Center(string s)
        {
            if (s == null) return "";
            if (s.Length >= Width) return s;
            return new string(' ', (Width - s.Length) / 2) + s;
        }
    }
}
