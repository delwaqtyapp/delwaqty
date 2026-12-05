using System;

namespace Delwaqty.Pos.Core.Printing
{
    /// <summary>
    /// Why a saved printer will not put paper in the shop's hand, in words the
    /// cashier can act on.
    ///
    /// A queue that is offline, paused, in error or out of paper accepts the job
    /// and prints nothing: the spooler takes it, PrintVisual returns clean, the
    /// program says "printed", and the customer is standing there. That is the
    /// one printer failure a shop reads as "the program is broken", so the queue
    /// is checked before the ticket is sent rather than after.
    ///
    /// The WPF layer reads the queue's flags - those properties need a spooler -
    /// and this decides, so the decision is covered by a test that needs none.
    /// </summary>
    public static class PrinterHealth
    {
        /// <summary>The problem in Arabic, or null when the queue looks usable.</summary>
        public static string Problem(bool offline, bool paused, bool inError, bool outOfPaper)
        {
            if (offline) return "الطابعة مش متصلة (Offline)";
            if (paused) return "الطابعة موقوفة (Paused)";
            if (outOfPaper) return "الورق خلص في الطابعة";
            if (inError) return "الطابعة فيها خطأ";
            return null;
        }
    }
}
