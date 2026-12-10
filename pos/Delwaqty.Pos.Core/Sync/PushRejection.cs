using System;
using System.Collections.Generic;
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

        /// <summary>
        /// Every refusal the server will repeat forever, as data.
        ///
        /// It is a list rather than rules inside IsTerminal because the owner's rule
        /// (8 Dec) is that each of these has a clearing path the till can reach, and a
        /// rule cannot be enumerated. The test that enforces it reads this list, so a
        /// new terminal code arrives here and fails that test until it has a way back -
        /// rather than being added in one place and forgotten in the other.
        ///
        ///   sale_void / SALE_HAS_RETURNS - the trigger refuses it on every attempt;
        ///   rpc:daily_close / SHIFT_NOT_OPEN - there is no shift to close, and no retry
        ///   will create one.
        /// </summary>
        public static IReadOnlyList<(string OpType, string Reason)> TerminalRefusals { get; } =
            new[]
            {
                ("sale_void", SaleHasReturns),
                ("rpc:daily_close", ShiftNotOpen),
            };

        public static bool IsTerminal(string opType, string reason)
        {
            if (string.IsNullOrEmpty(reason)) return false;
            var r = reason.Trim();
            foreach (var terminal in TerminalRefusals)
            {
                if (string.Equals(opType, terminal.OpType, StringComparison.Ordinal) &&
                    string.Equals(r, terminal.Reason, StringComparison.Ordinal))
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
            if (IsTerminal(opType, reason))
                return "الفاتورة عليها مرتجع، فلم يقبل الخادم إلغاءها. الأصناف والمبالغ المرتجعة في سجل المرتجعات: " +
                       "ألغِ المرتجع من هناك أولاً، وبعدها ينفع تلغي الفاتورة. الفاتورة نفسها لم تتغير على الخادم.";
            return "رفض الخادم عملية (" + (string.IsNullOrEmpty(reason) ? "بدون سبب" : reason) +
                   ") ولم تُعَد المحاولة. راجع تفاصيل المزامنة.";
        }
    }
}
