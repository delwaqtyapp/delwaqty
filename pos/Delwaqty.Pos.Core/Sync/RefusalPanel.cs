using System;
using System.Collections.Generic;
using System.Linq;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>Who is able to clear a refusal. The till's panel exists to answer this.</summary>
    public enum RefusalOwner
    {
        /// <summary>The cashier, by re-entering the sale correctly.</summary>
        Cashier,
        /// <summary>The shop owner, from inventory management - not from the till.</summary>
        ShopOwner,
        /// <summary>Nobody at the till. The row is handed over, not acted on.</summary>
        Nobody,
        /// <summary>Not a refusal at all: the answer could not say whether the write landed.</summary>
        NotARefusal,
    }

    /// <summary>What the panel offers for a row. Nothing means nothing - not a greyed button.</summary>
    public enum RefusalOffer
    {
        /// <summary>No control at all. The row is information and a sentence about who to tell.</summary>
        Nothing,
        /// <summary>Re-enter the invoice. The only clearing action a till can offer.</summary>
        ReenterInvoice,
        /// <summary>Nothing to do here: the op is still queued and will land by itself.</summary>
        WaitingForOwner,
        /// <summary>Read the shift log on the server before treating the close as failed.</summary>
        CheckShiftLog,
    }

    /// <summary>One line of the rejected-operations panel.</summary>
    public sealed class RefusalRow
    {
        public string OpId;
        public DateTimeOffset? At;
        public string OpType;
        public string Code;
        public string Arabic;
        public RefusalOwner Owner;
        public RefusalOffer Offer;
        /// <summary>Op id and code in one string, to paste into a message to the owner.</summary>
        public string CopyText;
    }

    /// <summary>
    /// The rejected-operations panel's content. The till already keeps every refused op
    /// (OutboxStore.MarkRejected: "the row stays for support and for the owner's screen"),
    /// and seven sentences in the app already send the cashier to "تفاصيل المزامنة". This
    /// class answers the only question the panel has to answer for each row: who can clear
    /// it. A refusal nobody at the till can clear gets no control at all - a greyed button
    /// invites a support call, a sentence saying who to tell does not.
    /// </summary>
    public static class RefusalPanel
    {
        /// <summary>
        /// The catalog-price refusal's code. Written as a literal rather than a constant
        /// because the constant arrives with the migration that can emit it (1080); this
        /// file has to compile on master, where that code cannot occur yet but the panel
        /// still has to know what to do with it the day it does. Switch it to
        /// PushRejection.CatalogPriceUnusable when 1080 lands.
        /// </summary>
        internal const string CatalogPriceUnusable = "CATALOG_PRICE_UNUSABLE";

        /// <summary>The code part of a reason, before the first colon. Same rule as
        /// PushRejection's own: the detail after the colon is never rendered.</summary>
        internal static string CodeOf(string reason)
        {
            if (string.IsNullOrEmpty(reason)) return "";
            var r = reason.Trim();
            var i = r.IndexOf(':');
            return i < 0 ? r : r.Substring(0, i);
        }

        public static RefusalRow For(RejectedOp op)
        {
            if (op == null) return null;
            var code = CodeOf(op.Reason);
            var row = new RefusalRow
            {
                OpId = op.OpId,
                At = op.At,
                OpType = op.Type,
                Code = code,
                Arabic = PushRejection.Arabic(op.Type, op.Reason),
            };

            // An unconfirmed close first: it left the queue with an answer that cannot say
            // whether the write landed, so it is not a refusal and must not read as one.
            if (string.Equals(op.Kind, PushRejection.KindUnconfirmed, StringComparison.Ordinal) ||
                PushRejection.IsUnconfirmed(op.Type, op.Reason))
            {
                row.Owner = RefusalOwner.NotARefusal;
                row.Offer = RefusalOffer.CheckShiftLog;
            }
            else if (string.Equals(op.Type, "sale", StringComparison.Ordinal) && IsCashierFixable(code))
            {
                row.Owner = RefusalOwner.Cashier;
                row.Offer = RefusalOffer.ReenterInvoice;
            }
            else if (string.Equals(code, CatalogPriceUnusable, StringComparison.Ordinal))
            {
                // Still queued, still going to land. The only wrong action available here is
                // re-ringing a sale that books itself.
                row.Owner = RefusalOwner.ShopOwner;
                row.Offer = RefusalOffer.WaitingForOwner;
            }
            else
            {
                row.Owner = RefusalOwner.Nobody;
                row.Offer = RefusalOffer.Nothing;
            }

            row.CopyText = string.IsNullOrEmpty(code) ? op.OpId : op.OpId + " " + code;
            return row;
        }

        /// <summary>
        /// What the last flush's failures mean. Two causes, two different actions, and a
        /// single "the flush failed" line would leave the cashier to guess which - he will
        /// guess wrong in whichever direction costs the shop a sale.
        /// </summary>
        public enum FlushState
        {
            /// <summary>Nothing failed.</summary>
            Reached,
            /// <summary>Nothing came back: the till could not reach the server. Try again.</summary>
            Unreachable,
            /// <summary>The server answered and refused the batch. Retrying will not fix it.</summary>
            RefusedByServer,
        }

        /// <summary>
        /// The codes the server itself returns. A failure carrying one of these means the
        /// batch reached the server and was refused; anything else (NO_RESULT, a socket
        /// exception's message) means it did not.
        /// </summary>
        private static readonly string[] ServerCodes =
        {
            "DEVICE_REQUIRED", "CUSTOMER_UNRESOLVED", "FOREIGN_PRODUCT", "SALE_NOT_FOUND",
            "SALE_STATE_UNSUPPORTED", "COMMISSION_MISSING", "INSURANCE_SHARE_MISMATCH",
            "PRO_REQUIRED", "UNKNOWN_OP", "SHIFT_NOT_OPEN", "SALE_HAS_RETURNS",
        };

        public static FlushState ClassifyFlush(IEnumerable<string> failureReasons)
        {
            if (failureReasons == null) return FlushState.Reached;
            var any = false;
            foreach (var reason in failureReasons)
            {
                any = true;
                var code = CodeOf(reason);
                foreach (var server in ServerCodes)
                    if (string.Equals(code, server, StringComparison.Ordinal))
                        return FlushState.RefusedByServer;
            }
            return any ? FlushState.Unreachable : FlushState.Reached;
        }

        /// <summary>
        /// The sale-line refusals the cashier can clear by re-entering the invoice. Listed
        /// here rather than read off PushRejection.IsTerminal: the two lists answer
        /// different questions (one is "will the server ever accept this", this one is "who
        /// fixes it"), and they only happen to overlap today. Reading the panel's answer off
        /// the queue's rule would make a future change to the queue silently change who the
        /// cashier is told to see.
        /// </summary>
        private static bool IsCashierFixable(string code)
        {
            return string.Equals(code, "NON_POSITIVE_QTY", StringComparison.Ordinal) ||
                   string.Equals(code, "MISSING_CLIENT_PRICE", StringComparison.Ordinal) ||
                   string.Equals(code, "NEGATIVE_CLIENT_PRICE", StringComparison.Ordinal) ||
                   string.Equals(code, "NON_FINITE_QTY", StringComparison.Ordinal) ||
                   string.Equals(code, "NON_FINITE_PRICE", StringComparison.Ordinal);
        }

        /// <summary>Newest first, which is the order the cashier remembers them in.</summary>
        public static List<RefusalRow> Build(IEnumerable<RejectedOp> ops)
        {
            var rows = new List<RefusalRow>();
            if (ops == null) return rows;
            foreach (var op in ops)
            {
                var row = For(op);
                if (row != null) rows.Add(row);
            }
            return rows.OrderByDescending(r => r.At ?? DateTimeOffset.MinValue).ToList();
        }
    }
}
