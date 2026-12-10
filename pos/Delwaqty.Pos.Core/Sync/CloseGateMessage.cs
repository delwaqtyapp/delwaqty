using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// What the till says when it refuses to close a shift because operations were refused and
    /// never went up. Written for the person at the counter, not for whoever reads the log:
    /// no server, no sync, no "operation" - bills that did not go.
    ///
    /// The last line names the way out, and it ships only once the override exists, so the
    /// first two lines have to stand on their own as a complete instruction. They do: review
    /// the list, resend what is fixed.
    /// </summary>
    public static class CloseGateMessage
    {
        /// <summary>
        /// The list's own title. The refusal points at this exact string, so a man looking for
        /// it on the screen finds it instead of a synonym for it.
        /// </summary>
        public const string PanelTitle = "فواتير ما اتبعتتش";

        public static string Refusal(int count, bool overrideAvailable)
        {
            var bills = ArabicPlural.Count(count,
                zero: "مافيش فواتير",
                one: "فاتورة واحدة",
                two: "فاتورتين",
                few: "{0} فواتير",
                many: "{0} فاتورة");

            var text = "مش هينفع تقفل الوردية دلوقتي: فيها " + bills + "." + "\n" +
                       "راجعهم من «" + PanelTitle + "» وابعت اللي اتصحح.";
            if (overrideAvailable)
                text += "\n" + "أو دوس «اقفل وسجّل» وهيسألك السبب.";
            return text;
        }
    }
}
