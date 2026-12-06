using System;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// Whether a shift the server still reports as open may be adopted as this till's
    /// current shift.
    ///
    /// The server keeps reporting a shift as open until its close reaches it. A pull
    /// response captured BEFORE the cashier closed the shift can be applied AFTER the
    /// close was acknowledged, and adopting it would put the next sale on a shift the
    /// server has already closed.
    ///
    /// This lived in the WPF window and compared the op type against "daily_close" and
    /// "shift_close". The till queues that op as "rpc:daily_close", so the comparison
    /// never matched and the guard never fired at all - it was green because it never
    /// ran. The type now has one name, in one place, and a test asserts it against the
    /// payload builder so a rename cannot silence this again.
    /// </summary>
    public static class ShiftAdoption
    {
        /// <summary>The op type the till queues for a shift close (OutboxPayloads.DailyClose).</summary>
        public const string DailyCloseOpType = "rpc:daily_close";

        /// <summary>
        /// True when the server's open shift may become this till's current shift.
        /// Refused when the till already has a shift, when the server reports none, when
        /// this device has ever queued a close for that shift - queued OR already
        /// acknowledged, because both mean the cashier closed it - and while this till
        /// has a shift opening the server has not acknowledged yet.
        ///
        /// That last one is the acknowledgment window: the server commits the open and
        /// answers with a server id, but the local->server map is written only when the
        /// response is applied. A pull in that gap reports that very shift as open, the
        /// close the cashier queued still carries the LOCAL id, and the close check above
        /// matches neither arm - no payload carrying the server id, no map row. Adopting
        /// it puts the next sale on a shift the cashier already closed and counted out.
        /// While an opening is unacknowledged this till's own identity is unknown, so no
        /// server shift can be judged safe to take.
        ///
        /// The last refusal in the outbox is a fact about a moment, and so is a pull
        /// response: a refusal written after the pull was requested is newer than the
        /// snapshot, and the snapshot's word about the shift is then the older fact.
        ///
        /// That order comes from this till's own durable counter, not from the clock. The
        /// request time and the refusal time both used to be wall-clock readings, so a
        /// backward step of more than the real gap between them made a stale pull look
        /// newer than the refusal that came after it, and the till reopened a shift the
        /// server had refused to close. The counter only goes up, so nothing reorders it.
        /// </summary>
        public static bool ShouldAdopt(string serverOpenShiftId, string currentShiftId,
            OutboxStore outbox, long pullSeq)
        {
            if (string.IsNullOrEmpty(serverOpenShiftId)) return false;
            if (!string.IsNullOrEmpty(currentShiftId)) return false;
            if (outbox != null)
            {
                if (outbox.HasPendingShiftOpen()) return false;
                if (outbox.HasCloseOpFor(serverOpenShiftId)) return false;
                // The snapshot's age, which is the whole point: a close this till queued
                // can be refused by the server AFTER this pull was requested and BEFORE
                // its answer is applied. That answer may still list the shift as open, and
                // it is older than the refusal. A rejected row no longer vetoes adoption
                // for good - a pull issued after the refusal must be free to take the
                // shift back - so the two timestamps are what decide. An unknown request
                // order value (zero) counts as older than any refusal: refusing costs one
                // tap, adopting a closed shift costs money.
                var refusedSeq = outbox.LastRejectedCloseSeq();
                if (refusedSeq.HasValue && pullSeq <= refusedSeq.Value) return false;
            }
            return true;
        }
    }
}
