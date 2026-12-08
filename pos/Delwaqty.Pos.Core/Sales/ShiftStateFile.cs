using System;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>The till's own record of the open shift, as it sits in shift.json.</summary>
    public sealed class ShiftState
    {
        /// <summary>The shift's local op id - the same value the server stores as pos_shifts.client_op_id.</summary>
        public string ShiftId;
        public decimal OpeningFloat;
        /// <summary>The server's id, once the open has been acknowledged. Null until then.</summary>
        public string ServerShiftId;
        /// <summary>A single pending close cash, which older builds stored in the fourth field.</summary>
        public decimal? LegacyPendingClose;
        /// <summary>
        /// The float could not be read, so <see cref="OpeningFloat"/> is zero because nothing was
        /// read, not because the shift opened with no money in it. Those are different facts and
        /// the till must not print the second when it means the first.
        /// </summary>
        public bool OpeningFloatUnreadable;
        /// <summary>
        /// The second field exactly as it was in the file. Kept so a file whose float cannot be
        /// read can still be written back with its identity updated and its unreadable figure
        /// intact - the evidence stays, and the shift id keeps moving.
        /// </summary>
        public string RawOpeningFloat;
        /// <summary>
        /// The fourth field could not be read. It is a close cash someone entered on an older
        /// build, and dropping it would lose a figure a person typed with nothing said.
        /// </summary>
        public bool LegacyPendingCloseUnreadable;
        /// <summary>The fourth field exactly as the file carried it, written back while it cannot be read.</summary>
        public string RawLegacyPendingClose;
    }

    /// <summary>
    /// The write and the read of the till's shift file, as one pair, because they have to agree.
    ///
    /// They did not. The file was written with `_currentFloat + "|"`, which formats in the current
    /// culture, and read back with a current-culture parse - so it round-tripped only while both
    /// halves were wrong on the same machine. A file that moved between machines, which happens on
    /// a restored backup, an adopted till, or two tills on one login with different Windows
    /// locales, read 12.50 back as 1250. Nothing in a test could see it, because MainWindow is not
    /// executable by any test.
    ///
    /// Both halves now go through <see cref="MoneyText"/>, so the amount is written with a dot and
    /// read by a parser that accepts a dot or a comma and consults no culture. A file written on a
    /// comma-decimal machine still reads on a dot-decimal one, and the reverse.
    /// </summary>
    public static class ShiftStateFile
    {
        /// <summary>`id|float|serverId`. The float goes through MoneyText.Money, never through string concatenation.</summary>
        public static string Serialize(string shiftId, decimal openingFloat, string serverShiftId)
        {
            return SerializeRaw(shiftId, MoneyText.Money(openingFloat), serverShiftId, null);
        }

        /// <summary>
        /// The same line with the float field written verbatim. Used only when the float could not
        /// be read: rewriting the file must not turn an unreadable figure into a zero this app
        /// made up, and not rewriting it at all would drop a server id the shift needs.
        /// </summary>
        public static string SerializeRaw(string shiftId, string rawOpeningFloat, string serverShiftId,
            string rawLegacyPendingClose = null)
        {
            var line = (shiftId ?? "") + "|" + (rawOpeningFloat ?? "") + "|" + (serverShiftId ?? "");
            // A fourth field that could not be read is carried through the save rather than
            // dropped: a number someone typed on an older build is not this app's to discard.
            return rawLegacyPendingClose == null ? line : line + "|" + rawLegacyPendingClose;
        }

        /// <summary>
        /// The line for a shift that has just opened. It cannot carry a legacy pending close: that
        /// field belongs to the shift the file is replacing, and a new shift that inherited it
        /// would hand the next close a figure from the previous one. A separate entry point rather
        /// than a nullable argument, because the difference IS the decision and a caller should not
        /// be able to make it by leaving something out.
        /// </summary>
        public static string SerializeNewShift(string shiftId, string rawOpeningFloat, string serverShiftId)
        {
            return SerializeRaw(shiftId, rawOpeningFloat, serverShiftId, null);
        }

        /// <summary>
        /// Reads what <see cref="Serialize"/> wrote, and what older builds wrote. A fourth field
        /// carries a pending close cash that #117 replaced with a queued op; it is returned rather
        /// than acted on here, because enqueuing is the caller's business.
        ///
        /// An unreadable amount does NOT fail the read. A self-opened shift carries a zero float,
        /// so zero is a real value, and returning false would make the caller drop the shift id and
        /// every sale that names it - losing money to avoid a wrong number is not a trade this till
        /// makes. It sets <see cref="ShiftState.OpeningFloatUnreadable"/> instead, and the caller
        /// refuses to show an expected cash or post a close from it.
        /// </summary>
        public static bool TryParse(string text, out ShiftState state)
        {
            state = null;
            if (text == null) return false;
            var parts = text.Split('|');
            if (parts.Length < 2) return false;

            var s = new ShiftState();
            s.ShiftId = parts[0].Length > 0 ? parts[0] : null;
            s.RawOpeningFloat = parts[1];
            decimal openingFloat;
            if (MoneyText.TryParse(parts[1], out openingFloat))
            {
                s.OpeningFloat = openingFloat;
            }
            else
            {
                s.OpeningFloatUnreadable = true;
            }
            if (parts.Length >= 3) s.ServerShiftId = parts[2].Length > 0 ? parts[2] : null;
            if (parts.Length >= 4)
            {
                s.RawLegacyPendingClose = parts[3];
                decimal pendingClose;
                if (MoneyText.TryParse(parts[3], out pendingClose))
                {
                    s.LegacyPendingClose = pendingClose;
                }
                else if (parts[3].Length > 0)
                {
                    // An empty fourth field is nothing to carry; a figure nobody can read is a
                    // value someone entered, and it is kept rather than silently dropped.
                    s.LegacyPendingCloseUnreadable = true;
                }
            }
            state = s;
            return true;
        }
    }
}
