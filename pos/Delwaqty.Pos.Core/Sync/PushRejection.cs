using System;
using System.Text.Json;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// A refusal the server will repeat forever (856). The outbox retries every
    /// pending op on every flush; that is right for a failure the network caused
    /// and wrong for an answer that cannot change. A refused write that retries
    /// forever is worse than one that says so once: the op leaves the queue, keeps
    /// the server's reason, and the till tells the owner in Arabic what to do.
    ///
    /// Only reasons proven to be permanent are listed. Anything else keeps
    /// retrying exactly as before, because dropping a write the server might have
    /// accepted later is far worse than one extra retry.
    /// </summary>
    public static class PushRejection
    {
        /// <summary>856: a sale that has a return on it can never be voided.</summary>
        public const string SaleHasReturns = "SALE_HAS_RETURNS";

        /// <summary>
        /// The close of a shift the server does not have OPEN. It answers this on every
        /// attempt, so retrying can only repeat it. Left pending, this answer also set the
        /// shift boundary that keeps every later shift_open, and every sale of those
        /// shifts, off the wire for the rest of the night.
        ///
        /// It is not proof that the close failed. cashier_daily_close matches the shift
        /// with closed_at IS NULL, so a close the server already applied - whose reply was
        /// lost on the way back - produces this same answer. The two cases cannot be told
        /// apart from here.
        /// </summary>
        public const string ShiftNotOpen = "SHIFT_NOT_OPEN";

        /// <summary>
        /// Nothing was sent: the sale's shift has not reached the server yet, so pushing now
        /// would strand the sale with an id the server cannot resolve. Waiting is the answer,
        /// not a refusal.
        /// </summary>
        public const string ShiftNotSynced = "SHIFT_NOT_SYNCED";

        /// <summary>
        /// The server answered that the sale a void is for does not exist. No number of
        /// retries makes it exist, so this is not "unconfirmed" - it is a definite no.
        /// </summary>
        public const string VoidSaleNotOnServer = "VOID_SALE_NOT_ON_SERVER";

        /// <summary>
        /// The server could not confirm the sale's state, so the void was not sent. A requeue
        /// ships only when the prior reversal is proven to still stand; "I could not ask" is
        /// not proof, and the op stays refused for the cashier to press again.
        /// </summary>
        public const string VoidStateUnknown = "VOID_STATE_UNKNOWN";

        /// <summary>The server refused, and it will refuse the same way on every retry.</summary>
        public const string KindRefused = "refused";

        /// <summary>
        /// The server answered for good, but the answer cannot say whether the write landed.
        /// A close answered SHIFT_NOT_OPEN is exactly what a close the server already applied
        /// looks like once its reply is lost, so it is not a refusal and is not recorded as
        /// one.
        /// </summary>
        public const string KindUnconfirmed = "unconfirmed";

        /// <summary>Not a refusal the till can retry: nothing was refused, or it was unconfirmed.</summary>
        public const string NotRetryable = "NOT_RETRYABLE";

        /// <summary>
        /// True when the answer leaves the queue but cannot say whether the write landed: a
        /// close answered SHIFT_NOT_OPEN. The till must not record it as a refusal.
        /// </summary>
        public static bool IsUnconfirmed(string opType, string reason)
        {
            return string.Equals(opType, "rpc:daily_close", StringComparison.Ordinal) &&
                   string.Equals((reason ?? "").Trim(), ShiftNotOpen, StringComparison.Ordinal);
        }

        public static bool IsTerminal(string opType, string reason)
        {
            if (string.IsNullOrEmpty(reason)) return false;
            var r = reason.Trim();
            // The void of a returned sale: the trigger refuses it on every attempt,
            // so no number of retries will ever make it land.
            if (string.Equals(opType, "sale_void", StringComparison.Ordinal) &&
                string.Equals(r, SaleHasReturns, StringComparison.Ordinal))
                return true;
            // A close for a shift the server does not have open: it has nothing to
            // close, and no retry will change that.
            if (string.Equals(opType, "rpc:daily_close", StringComparison.Ordinal) &&
                string.Equals(r, ShiftNotOpen, StringComparison.Ordinal))
                return true;
            return false;
        }

        /// <summary>
        /// The sale op id inside a sale_void payload (payload.sale_op_id), or null.
        /// The till needs it to put the sale back on its own books when the server
        /// refuses that void for good.
        /// </summary>
        public static string SaleOpIdOf(string payloadJson)
        {
            if (string.IsNullOrWhiteSpace(payloadJson)) return null;
            try
            {
                using (var doc = JsonDocument.Parse(payloadJson))
                {
                    var root = doc.RootElement;
                    // The outbox stores the payload as OutboxOp built it (Enqueue writes
                    // PayloadJson verbatim), so sale_op_id sits at the ROOT. Looking only
                    // under "payload" found nothing, which would have left the till showing
                    // a refused void as cancelled while the books still carried the sale.
                    // The nested form is still accepted: a payload read back from a wrapped
                    // push body carries it under "payload".
                    if (root.TryGetProperty("sale_op_id", out var direct) &&
                        direct.ValueKind == JsonValueKind.String)
                        return direct.GetString();
                    if (root.TryGetProperty("payload", out var p) &&
                        p.TryGetProperty("sale_op_id", out var v) &&
                        v.ValueKind == JsonValueKind.String)
                        return v.GetString();
                }
            }
            catch { }
            return null;
        }

        /// <summary>What the owner reads. Never the status code alone.</summary>
        public static string Arabic(string opType, string reason)
        {
            // The close branch comes first on purpose: it is also terminal, and the
            // sale-void text below would tell the owner about a return that does not
            // exist on this op.
            if (string.Equals((reason ?? "").Trim(), VoidSaleNotOnServer, StringComparison.Ordinal))
                return "الفاتورة اللي بتحاول تلغيها مش موجودة على الخادم خالص، فمش هينفع تلغيها من هنا. كلّم الدعم وهما يظبطوها معاك.";
            if (string.Equals((reason ?? "").Trim(), VoidStateUnknown, StringComparison.Ordinal))
                return "ما قدرناش نتأكد من حالة الفاتورة على الخادم، فما اتبعتش الإلغاء. جرّب تاني لما النت يرجع.";
            if (IsUnconfirmed(opType, reason))
                // The close may have LANDED: the server refuses a repeat close of a shift it
                // already closed with the same answer it gives for one that was never open.
                // Telling the owner "the close failed" here is telling him to write off a
                // close that went through, so the message says what the till actually knows
                // and sends him to the shift log for the rest.
                return "الخادم رد بأن الوردية غير مفتوحة عنده، فلن يُقبل إغلاقها مهما أُعيدت المحاولة، " +
                       "وقد أُزيل من طابور المزامنة. قد يكون إغلاقك وصل إليه قبل أن تنقطع الإجابة، " +
                       "فيكون الإغلاق قد تم؛ وقد تكون الوردية أُغلقت من جهاز آخر. راجع الوردية في " +
                       "سجل الورديات على الخادم قبل أن تحسب النقدية فاشلة، ولو فيه فرق سجّله.";
            if (IsTerminal(opType, reason))
                return "الفاتورة عليها مرتجع، فلم يقبل الخادم إلغاءها. الأصناف والمبالغ المرتجعة في سجل المرتجعات: " +
                       "ألغِ المرتجع من هناك أولاً، وبعدها ينفع تلغي الفاتورة. الفاتورة نفسها لم تتغير على الخادم.";
            return "رفض الخادم عملية (" + (string.IsNullOrEmpty(reason) ? "بدون سبب" : reason) +
                   ") ولم تُعَد المحاولة. راجع تفاصيل المزامنة.";
        }
    }
}
