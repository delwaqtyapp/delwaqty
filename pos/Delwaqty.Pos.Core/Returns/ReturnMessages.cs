using System;
using System.Globalization;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Core.Returns
{
    /// <summary>Arabic texts for every way the server can refuse a return (856), and the quantity reader.</summary>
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

        /// <summary>Nothing was sent, nothing was written, and the cashier must not pay the customer yet.</summary>
        public const string NothingWritten = "لم يُسجَّل شيء، ولم يُدفع للعميل شيء.";

        /// <summary>
        /// 999: the line's share of the money rounds to zero. The whole remaining line is the only
        /// selection whose cumulative rounding can still pay out what is left on it.
        /// </summary>
        public static string FullLineOffer(string name, decimal refundableQty)
        {
            return "الصنف «" + (string.IsNullOrWhiteSpace(name) ? "صنف" : name) + "» لا يوجد له مبلغ يُرد بالكمية المختارة. " +
                   "المتبقي من الصنف: " + ReturnLines.QtyText(refundableQty) + ". ترجيع الكمية كلها؟";
        }

        /// <summary>
        /// 999: even the whole remaining line has no money on it. The goods can still come back and
        /// the customer is owed nothing, but the cashier has to say so.
        /// </summary>
        public static string ZeroValueOffer(string name, decimal refundableQty)
        {
            return "المبلغ المتبقي من «" + (string.IsNullOrWhiteSpace(name) ? "صنف" : name) + "» صفر بالكامل، " +
                   "والكمية المتبقية: " + ReturnLines.QtyText(refundableQty) + ". " +
                   "الكمية ترجع للمخزون ولا يُدفع للعميل أي مبلغ. تسجيل مرتجع بدون مبلغ؟";
        }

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
                case "ZERO_VALUE_LINE":
                    return refundableQty.HasValue
                        ? "الصنف المختار لا يوجد له مبلغ متبقٍّ يُرد. المتبقي من الصنف: " + refundableQty.Value.ToString("0.###", CultureInfo.InvariantCulture) + ". أعد المحاولة بترجيع الكمية كلها."
                        : "الصنف المختار لا يوجد له مبلغ متبقٍّ يُرد. أعد المحاولة بترجيع الكمية كلها.";
                case "ZERO_VALUE_NOT_ZERO": return "الخادم رفض تسجيل مرتجع بدون مبلغ لأن الصنف له مبلغ يُرد. لم يُسجَّل شيء.";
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

        /// <summary>
        /// True and the invariant text when the cashier typed a positive quantity, and the reason
        /// when he did not.
        ///
        /// ONE parser for every quantity in the till: this asks the same entry point the sale
        /// quantity box asks, so a figure refused here is a figure the sale would have refused and
        /// a figure read here is read the same way there. It used to have rules of its own - a
        /// comma was mapped to a dot before parsing, so "1,234" came out as 1.234 and was ACCEPTED
        /// with no message, on the one screen where the number is money leaving the drawer. The
        /// mapping was the whole defect: by the time the parser saw the text, the ambiguity had
        /// already been resolved by a string replacement, so there was nothing left to refuse.
        ///
        /// The text it returns is a decimal printed invariant, not what he typed, because it goes
        /// into a JSON number (see ReturnLines): "1,234" must never reach that string even if a
        /// later change lets the figure through.
        /// </summary>
        public static bool TryParseQty(string text, out string invariant, out string problem)
        {
            invariant = null;
            problem = null;
            decimal v;
            if (!MoneyText.TryParseQuantity(text, out v, out problem, countedFirst: true)) return false;
            if (v <= 0m) return false;
            invariant = v.ToString(CultureInfo.InvariantCulture);
            return true;
        }
    }
}
