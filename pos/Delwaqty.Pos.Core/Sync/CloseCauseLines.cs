using System.Collections.Generic;
using System.Text;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// The lines the close screen prints under its totals when a bill never reached the system.
    ///
    /// Two numbers that differ and no sentence is how a shopkeeper concludes the app is taking
    /// his money: he cannot act on a difference, so he assumes the worst. Each line names the
    /// bill, says it did not go up, says whose job it is to fix it, and carries no code - the
    /// code is for us, not for him.
    /// </summary>
    public static class CloseCauseLines
    {
        /// <summary>One line per outstanding op, or an empty list when nothing is waiting.</summary>
        public static List<string> Build(IEnumerable<OutstandingOp> outstanding)
        {
            var lines = new List<string>();
            if (outstanding == null) return lines;
            foreach (var op in outstanding)
            {
                var what = Subject(op);
                var why = PushRejection.ShortCause(op.Type, op.Reason);
                lines.Add(what + " لسه ما اترفعتش للنظام: " + why + ".");
            }
            return lines;
        }

        /// <summary>The bill as the till already names it elsewhere: the short id it prints.</summary>
        private static string Subject(OutstandingOp op)
        {
            var id = (op.OpId ?? "");
            var shortId = id.Length > 8 ? id.Substring(0, 8) : id;
            if (string.Equals(op.Type, "sale_void", System.StringComparison.Ordinal))
                return "إلغاء الفاتورة #" + shortId;
            if (string.Equals(op.Type, "sale", System.StringComparison.Ordinal))
                return "الفاتورة #" + shortId;
            return "عملية #" + shortId;
        }

        /// <summary>The whole block, one line each, or an empty string when nothing is waiting.</summary>
        public static string Block(IEnumerable<OutstandingOp> outstanding)
        {
            var lines = Build(outstanding);
            if (lines.Count == 0) return "";
            var sb = new StringBuilder();
            foreach (var l in lines) sb.Append('\n').Append(l);
            return sb.ToString();
        }
    }
}
