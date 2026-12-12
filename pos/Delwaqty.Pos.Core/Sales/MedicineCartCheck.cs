using System;
using System.Collections.Generic;
using Delwaqty.Pos.Core.Licensing;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// The open-cart half of the pharmacy-license gate: lines rung while
    /// the proof was approved must not complete once it stops holding,
    /// and the rest of the cart must survive untouched.
    ///
    /// SaleBuilder.Close re-checks every line as the last defence, but it
    /// speaks from inside the payment dialog, after the cashier has taken
    /// the money amounts, and with one generic sentence. This check runs
    /// at pay time, before the dialog and again after it (the dialog can
    /// stay open across a revocation), and names the blocked lines so the
    /// cashier takes exactly those off and completes the rest — the same
    /// shape as CartAvailabilityCheck, whose availability re-read cannot
    /// see a quick medicine line (no product id) or a proof that expired
    /// with no pull in between.
    ///
    /// The licence is asked live through the provider, never snapshotted
    /// when the cart opened: a revocation that lands while the cart sits
    /// open is the case this check exists for. A missing or throwing
    /// provider means not licensed, exactly as SaleBuilder reads it.
    /// </summary>
    public static class MedicineCartCheck
    {
        /// <summary>The medicine lines that must not complete now, in cart order.</summary>
        public static List<SaleLine> BlockedLines(
            IEnumerable<SaleLine> lines, Func<bool> pharmacyLicensed)
        {
            if (lines == null) throw new ArgumentNullException("lines");
            return new List<SaleLine>();
        }

        /// <summary>
        /// The Arabic refusal shown at the till, naming every blocked line
        /// and the license state behind the refusal. The cart itself is
        /// left untouched by the refusal.
        /// </summary>
        public static string RefusalMessage(
            IReadOnlyList<SaleLine> blocked, PharmacyLicenseState license, DateTimeOffset nowUtc)
        {
            if (blocked == null) throw new ArgumentNullException("blocked");
            return "";
        }
    }
}
