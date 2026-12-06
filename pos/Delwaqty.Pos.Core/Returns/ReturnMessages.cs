using System;
using System.Globalization;
using System.Text;

namespace Delwaqty.Pos.Core.Returns
{
    /// <summary>Arabic texts for every way the server can refuse a return (856), and the qty normaliser.</summary>
    public static class ReturnMessages
    {
        /// <summary>A return needs the server's answer before any cash leaves the drawer. No queue, nothing written.</summary>
        public const string NoConnection =
            "المرتجع يحتاج اتصالاً بالإنترنت لأن الفلوس بتخرج من الدرج. اتصل ثم أعد المحاولة. لم يُسجَّل شيء ولا تدفع للعميل الآن.";

        public const string NotLinked =
            "الجهاز غير مربوط بمتجر، فلا يمكن تسجيل مرتجع من هنا.";

        public const string SaleNotSynced =
            "هذه الفاتورة لم تصل للخادم بعد. انتظر حتى تكتمل المزامنة ثم أعد المحاولة.";

        public const string LocallyVoided = "الفاتورة ملغاة، ولا يوجد ما يُرجَع.";

        public static string Arabic(string code, decimal? refundableQty = null)
        {
            switch (code)
            {
                case "SALE_NOT_FOUND": return SaleNotSynced;
                case "SALE_VOIDED": return LocallyVoided;
                case "NOTHING_TO_RETURN": return "اختر صنفاً وكمية للمرتجع.";
                case "INVALID_QTY": return "الكمية غير صحيحة. الأصناف بالعدد تُرجَع بأعداد صحيحة فقط.";
                case "DUPLICATE_LINE": return "الصنف مكرر في المرتجع.";
                case "LINE_NOT_FOUND": return "الصنف غير موجود في هذه الفاتورة.";
                case "QTY_EXCEEDS_REFUNDABLE":
                    return refundableQty.HasValue
                        ? "الكمية أكبر من المتبقي للإرجاع. المتبقي من هذا الصنف: " + refundableQty.Value.ToString("0.###", CultureInfo.InvariantCulture)
                        : "الكمية أكبر من المتبقي للإرجاع.";
                case "ZERO_VALUE": return "قيمة الأصناف المختارة صفر، فلا يوجد مبلغ يُرد.";
                case "NO_OPEN_SHIFT": return "افتح وردية أولاً. المرتجع بيُسجَّل على الوردية المفتوحة لأن الفلوس بتخرج من درجها.";
                case "MERCHANT_SUSPENDED": return "المتجر موقوف، فلا يمكن تسجيل مرتجع.";
                case "RETURN_NOT_FOUND": return "المرتجع غير موجود.";
                case "ALREADY_UNDONE": return "هذا المرتجع تم إلغاؤه بالفعل.";
                case "UNDO_SHIFT_CLOSED": return "لا يمكن إلغاء المرتجع بعد تقفيل الوردية التي سُجّل فيها.";
                case "INVALID_OP": return "تعذر تسجيل العملية، أعد المحاولة.";
                case "IDEMPOTENCY_CONFLICT": return "تعذر تسجيل العملية، أعد المحاولة.";
                default: return "رفض الخادم المرتجع (" + (code ?? "UNKNOWN") + "). لم يُسجَّل شيء.";
            }
        }

        /// <summary>Arabic-Indic digits and the Arabic decimal separator to ASCII, so "٢" and "١٫٥" parse.</summary>
        public static string NormalizeQty(string text)
        {
            if (text == null) return "";
            var sb = new StringBuilder();
            foreach (var ch in text.Trim())
            {
                if (ch >= '\u0660' && ch <= '\u0669') sb.Append((char)('0' + (ch - '\u0660')));
                else if (ch >= '\u06F0' && ch <= '\u06F9') sb.Append((char)('0' + (ch - '\u06F0')));
                else if (ch == '\u066B' || ch == '\u060C' || ch == ',') sb.Append('.');
                else sb.Append(ch);
            }
            return sb.ToString();
        }

        /// <summary>True and the invariant text when the cashier typed a positive quantity.</summary>
        public static bool TryParseQty(string text, out string invariant)
        {
            invariant = null;
            var t = NormalizeQty(text);
            if (t.Length == 0) return false;
            decimal d;
            if (!decimal.TryParse(t, NumberStyles.Number, CultureInfo.InvariantCulture, out d) || d <= 0m) return false;
            invariant = t;
            return true;
        }
    }
}
