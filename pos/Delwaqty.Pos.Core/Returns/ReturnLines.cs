using System.Collections.Generic;
using System.Globalization;
using System.Text;

namespace Delwaqty.Pos.Core.Returns
{
    /// <summary>
    /// One line of a return as the till sends it (1015). Qty is the text the cashier typed, or the
    /// server's refundable quantity when the till offers the whole remaining line. Nothing here
    /// prices anything: the server does.
    /// </summary>
    public sealed class ReturnPick
    {
        public int LineIndex;
        public string Name;
        public decimal RefundableQty;
        public string Qty;
        /// <summary>The cashier confirmed the goods come back with no money (1015).</summary>
        public bool ZeroValue;
    }

    /// <summary>
    /// The JSON array cashier_return_sale takes: [{"line_index":0,"qty":1}], and "zero_value":true
    /// only on a line the cashier confirmed as goods-only. Built here rather than in the window so
    /// the shape it sends is testable.
    /// </summary>
    public static class ReturnLines
    {
        public static string Json(IList<ReturnPick> picks)
        {
            var sb = new StringBuilder("[");
            for (var i = 0; i < picks.Count; i++)
            {
                if (i > 0) sb.Append(',');
                var p = picks[i];
                sb.Append("{\"line_index\":").Append(p.LineIndex.ToString(CultureInfo.InvariantCulture));
                sb.Append(",\"qty\":").Append(string.IsNullOrEmpty(p.Qty) ? "0" : p.Qty);
                if (p.ZeroValue) sb.Append(",\"zero_value\":true");
                sb.Append('}');
            }
            sb.Append(']');
            return sb.ToString();
        }

        /// <summary>A quantity as the server accepts it: invariant digits, at most three decimals.</summary>
        public static string QtyText(decimal qty)
        {
            return qty.ToString("0.###", CultureInfo.InvariantCulture);
        }
    }
}
