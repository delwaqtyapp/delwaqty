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
        /// 1151: a sale the server refuses outright - a line whose quantity is zero or
        /// negative, a client-priced line with no price, a client-priced line priced
        /// below zero. Each reason carries a detail after the first colon: a product id
        /// for the quantity refusal, a line name for the two price refusals. The suffix
        /// is a lookup key against the local sale, never something the cashier reads.
        /// </summary>
        public const string NonPositiveQty = "NON_POSITIVE_QTY";
        public const string MissingClientPrice = "MISSING_CLIENT_PRICE";
        public const string NegativeClientPrice = "NEGATIVE_CLIENT_PRICE";
        public const string NonFiniteQty = "NON_FINITE_QTY";
        public const string NonFinitePrice = "NON_FINITE_PRICE";

        /// <summary>
        /// 1151 (review): a line whose price came from the products row and is not a finite
        /// number. Unlike the refusals above, the till did not send this number and cannot
        /// change it - the shop's catalog owns it - so this one is deliberately NOT terminal.
        /// The op stays in the queue and the next flush after the price is corrected books
        /// it. Nothing non-finite is recorded either way: the server still refuses.
        /// </summary>
        public const string CatalogPriceUnusable = "CATALOG_PRICE_UNUSABLE";

        /// <summary>The reason without its detail: everything before the first colon.</summary>
        public static string CodeOf(string reason)
        {
            if (string.IsNullOrEmpty(reason)) return "";
            var r = reason.Trim();
            var i = r.IndexOf(':');
            return i < 0 ? r : r.Substring(0, i);
        }

        /// <summary>
        /// The detail the server put after the first colon, or null. A product id for a
        /// quantity refusal, a line name for a price refusal. Used to find the line in the
        /// local record; never rendered, because for a quantity refusal it is a uuid.
        /// </summary>
        public static string DetailOf(string reason)
        {
            if (string.IsNullOrEmpty(reason)) return null;
            var r = reason.Trim();
            var i = r.IndexOf(':');
            if (i < 0 || i == r.Length - 1) return null;
            var d = r.Substring(i + 1).Trim();
            return d.Length == 0 ? null : d;
        }

        /// <summary>The server refused, and it will refuse the same way on every retry.</summary>
        public const string KindRefused = "refused";

        /// <summary>
        /// The server answered for good, but the answer cannot say whether the write landed.
        /// A close answered SHIFT_NOT_OPEN is exactly what a close the server already applied
        /// looks like once its reply is lost, so it is not a refusal and is not recorded as
        /// one.
        /// </summary>
        public const string KindUnconfirmed = "unconfirmed";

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
            // 1151: a sale the server will not take, whatever the retry. The code is
            // compared, not the whole reason, because the reason carries a detail
            // suffix. A reason that merely starts with one of these codes is a
            // different code and keeps retrying.
            //
            // CatalogPriceUnusable is absent on purpose: it is a refusal, but its cause is
            // a catalog price the shop owner can correct, so the op has to stay queued and
            // land by itself afterwards. A refusal nobody at the till can clear is a dead
            // end; this one has an owner who is not standing at the counter.
            //
            // If someone adds it to the list below, two things break and neither is visible
            // from here: the sale leaves the queue for good and can never be booked, even
            // after the catalog price is fixed - so the shop is short one sale with no
            // record that it ever happened - and the cashier is told to correct a price he
            // has no screen to correct, so he re-rings the sale and takes the money twice.
            // A test pins the list (PushRejectionTests), which is the second guard; this
            // comment is the first, and it exists because "not terminal" reads like an
            // oversight to anyone tidying this file.
            if (string.Equals(opType, "sale", StringComparison.Ordinal))
            {
                var code = CodeOf(r);
                if (string.Equals(code, NonPositiveQty, StringComparison.Ordinal) ||
                    string.Equals(code, MissingClientPrice, StringComparison.Ordinal) ||
                    string.Equals(code, NegativeClientPrice, StringComparison.Ordinal) ||
                    string.Equals(code, NonFiniteQty, StringComparison.Ordinal) ||
                    string.Equals(code, NonFinitePrice, StringComparison.Ordinal))
                    return true;
            }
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

        /// <summary>
        /// The cause as a clause that finishes the sentence "this bill did not go up because
        /// ...". Short, no code, and it says whose job the fix is when that is not the cashier.
        /// Used by the close screen, where a difference with no reason is worse than a long line.
        /// </summary>
        public static string ShortCause(string opType, string reason)
        {
            var code = CodeOf(reason);
            if (string.Equals(code, CatalogPriceUnusable, StringComparison.Ordinal))
                return "سعرها في المخزن بايظ، وصاحب المحل لازم يصلحه";
            if (string.Equals(code, NonPositiveQty, StringComparison.Ordinal) ||
                string.Equals(code, NonFiniteQty, StringComparison.Ordinal))
                return "فيها كمية غير صحيحة، وصحّحها وأعد إدخالها";
            if (string.Equals(code, MissingClientPrice, StringComparison.Ordinal) ||
                string.Equals(code, NegativeClientPrice, StringComparison.Ordinal) ||
                string.Equals(code, NonFinitePrice, StringComparison.Ordinal))
                return "فيها سعر غير صحيح، وصحّحه وأعد إدخالها";
            if (IsUnconfirmed(opType, reason))
                return "الخادم ما أكّدش إنها وصلت، فراجعها في سجل الورديات";
            return "محتاجة مراجعة";
        }

        /// <summary>What the owner reads. Never the status code alone.</summary>
        public static string Arabic(string opType, string reason)
        {
            // The close branch comes first on purpose: it is also terminal, and the
            // sale-void text below would tell the owner about a return that does not
            // exist on this op.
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
            // 1151: a sale the server refused outright. The sentence says what happened
            // and what to do; the line itself is named in the sync panel from the local
            // record, so no identifier and no detail suffix appears here.
            if (string.Equals(opType, "sale", StringComparison.Ordinal))
            {
                var saleCode = CodeOf(reason);
                if (string.Equals(saleCode, NonPositiveQty, StringComparison.Ordinal))
                    return "الفاتورة فيها صنف بكمية صفر أو أقل، فلم يقبلها الخادم. لم تُسجَّل على الخادم ولم تُعَد المحاولة. " +
                           "صحّح كمية الصنف وأعد إدخال الفاتورة، والصنف المرفوض مذكور في تفاصيل المزامنة.";
                if (string.Equals(saleCode, MissingClientPrice, StringComparison.Ordinal))
                    return "الفاتورة فيها صنف غير مسجّل في المخزن وبلا سعر، فلم يقبلها الخادم. لم تُسجَّل على الخادم ولم تُعَد المحاولة. " +
                           "حدّد سعر الصنف وأعد إدخال الفاتورة، والصنف المرفوض مذكور في تفاصيل المزامنة.";
                if (string.Equals(saleCode, NegativeClientPrice, StringComparison.Ordinal))
                    return "الفاتورة فيها صنف بسعر سالب، فلم يقبلها الخادم. لم تُسجَّل على الخادم ولم تُعَد المحاولة. " +
                           "صحّح سعر الصنف وأعد إدخال الفاتورة، والصنف المرفوض مذكور في تفاصيل المزامنة.";
                // 1151 (M2): a quantity or a price that is not a finite number. Its own
                // sentence, matched on its own code: "zero or less" is false for NaN,
                // and reusing it would tell the cashier something that is not true.
                if (string.Equals(saleCode, NonFiniteQty, StringComparison.Ordinal))
                    return "الفاتورة فيها صنف بكمية غير صالحة، فلم يقبلها الخادم. لم تُسجَّل على الخادم ولم تُعَد المحاولة. " +
                           "صحّح كمية الصنف وأعد إدخال الفاتورة، والصنف المرفوض مذكور في تفاصيل المزامنة.";
                if (string.Equals(saleCode, NonFinitePrice, StringComparison.Ordinal))
                    return "الفاتورة فيها صنف بسعر غير صالح، فلم يقبلها الخادم. لم تُسجَّل على الخادم ولم تُعَد المحاولة. " +
                           "صحّح سعر الصنف وأعد إدخال الفاتورة، والصنف المرفوض مذكور في تفاصيل المزامنة.";
                // 1151 (review): the same non-finite price, but this one came from the
                // catalog. The cashier cannot fix it, so the sentence names the owner and
                // says the sale will go by itself; telling him to correct and re-enter
                // would be asking for something he has no way to do.
                if (string.Equals(saleCode, CatalogPriceUnusable, StringComparison.Ordinal))
                    return "الفاتورة فيها صنف سعره في المخزن غير صالح، فلم يقبلها الخادم. لم تُسجَّل، وهي باقية في الطابور " +
                           "وستُرسَل لوحدها بعد تصحيح السعر. صحّح سعر الصنف من إدارة المخزن، والصنف مذكور في تفاصيل المزامنة.";
            }
            if (IsTerminal(opType, reason))
                return "الفاتورة عليها مرتجع، فلم يقبل الخادم إلغاءها. الأصناف والمبالغ المرتجعة في سجل المرتجعات: " +
                       "ألغِ المرتجع من هناك أولاً، وبعدها ينفع تلغي الفاتورة. الفاتورة نفسها لم تتغير على الخادم.";
            return "رفض الخادم عملية (" + (string.IsNullOrEmpty(reason) ? "بدون سبب" : reason) +
                   ") ولم تُعَد المحاولة. راجع تفاصيل المزامنة.";
        }
    }
}
