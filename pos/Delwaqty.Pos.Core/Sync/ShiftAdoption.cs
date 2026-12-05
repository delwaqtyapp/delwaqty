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
        /// Refused when the till already has a shift, when the server reports none, and
        /// when this device has ever queued a close for that shift - queued OR already
        /// acknowledged, because both mean the cashier closed it.
        /// </summary>
        public static bool ShouldAdopt(string serverOpenShiftId, string currentShiftId, OutboxStore outbox)
        {
            if (string.IsNullOrEmpty(serverOpenShiftId)) return false;
            if (!string.IsNullOrEmpty(currentShiftId)) return false;
            if (outbox != null && outbox.HasCloseOpFor(serverOpenShiftId)) return false;
            return true;
        }
    }
}
