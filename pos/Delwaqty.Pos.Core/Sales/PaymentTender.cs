using System;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// What one payment entry decides, with no UI in it: whether to record anything, how much to
    /// record, how much change to hand back, and - when it refuses - the sentence the cashier
    /// reads. It lived in PaymentDialog.AddAmount, where nothing could execute it: the test
    /// project is Delwaqty.Pos.Core.Tests and the WPF project is only built, never run by a test.
    /// The arithmetic that decides how much cash leaves the drawer was therefore verified by
    /// reading it, which is not verification.
    /// </summary>
    public sealed class TenderDecision
    {
        /// <summary>False means nothing is recorded and RefusalAr is shown.</summary>
        public bool Accept;

        /// <summary>
        /// The amount to record. For cash tendered over the remainder this is the REMAINDER, not
        /// the tendered amount: the server refuses an overpayment, and the drawer never kept the
        /// difference - the customer did, as change. That rule is one line from looking wrong, and
        /// a test pins it.
        /// </summary>
        public decimal RecordedAmount;

        /// <summary>Cash to hand back. Zero for every method that cannot give change.</summary>
        public decimal Change;

        /// <summary>The Arabic sentence for the cashier when Accept is false.</summary>
        public string RefusalAr;

        /// <summary>
        /// True when the refusal needs no message: cancelling the amount prompt, or a sale with
        /// nothing left to pay, both return to the dialog silently today and must keep doing so.
        /// </summary>
        public bool Silent;

        public static TenderDecision Refuse(string messageAr)
        {
            return new TenderDecision { Accept = false, RefusalAr = messageAr };
        }

        public static TenderDecision RefuseSilently(string messageAr)
        {
            return new TenderDecision { Accept = false, RefusalAr = messageAr, Silent = true };
        }
    }

    /// <summary>
    /// The payment-entry rules, extracted from the dialog so they can be tested. The behaviour is
    /// the dialog's, unchanged: the same expression for the remainder, the same rounding for the
    /// change, the same refusal for a method that cannot give change, and the same amount recorded.
    /// </summary>
    public static class PaymentTender
    {
        public const string SettledAr =
            "لا يوجد مبلغ متبقٍ على هذه الفاتورة.";

        public const string NothingTenderedAr =
            "اكتب مبلغا أكبر من صفر.";

        /// <summary>
        /// What is still owed. Deliberately not rounded: every input is already two decimals, and
        /// an extraction that adds rounding would change behaviour while looking like a move.
        /// </summary>
        public static decimal Remainder(decimal total, decimal paid)
        {
            return total - paid;
        }

        public static TenderDecision Decide(string method, decimal tendered, decimal remainder)
        {
            if (remainder <= 0)
                return TenderDecision.RefuseSilently(SettledAr);
            if (tendered <= 0)
                return TenderDecision.RefuseSilently(NothingTenderedAr);

            if (tendered > remainder)
            {
                if (method == "cash")
                {
                    // Cash handed over exceeds what is due: record only the amount due (the
                    // server rejects overpayment) and hand back the difference.
                    return new TenderDecision
                    {
                        Accept = true,
                        RecordedAmount = tendered, // MUTATION: records the tendered amount
                        Change = Math.Round(tendered - remainder, 2, MidpointRounding.AwayFromZero),
                    };
                }

                // A transfer, a card or a deferred amount never gives change. Refused at entry,
                // in Arabic, before anything is recorded - an overpayment used to reach the close
                // and die there with an English error.
                return TenderDecision.Refuse(
                    "المبلغ أكبر من المطلوب (" + MoneyText.Money(remainder) + "). " +
                    "التحويل والكارت والآجل لا يرجّعوا باقي — اكتب المبلغ المطلوب بالظبط.");
            }

            return new TenderDecision { Accept = true, RecordedAmount = tendered, Change = 0m };
        }
    }
}
