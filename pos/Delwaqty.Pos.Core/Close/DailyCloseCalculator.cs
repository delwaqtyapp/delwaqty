using System.Collections.Generic;
using System.Linq;

namespace Delwaqty.Pos.Core.Close
{
    /// <summary>
    /// Client-side expected-cash math. The server (cashier_daily_close, 856/984) computes
    /// opening float + cash sales - cash handed back for returns taken in the shift.
    /// Debt repayments collected in cash also enter the drawer, so the till's figure adds
    /// them too; the server close does not count them yet (pos_debt_ledger carries no
    /// shift), which is a server-side gap, not a reason to show the cashier a false
    /// surplus. A null movement figure means its source could not be read: the result
    /// is flagged incomplete instead of silently treating the movement as zero.
    /// </summary>
    public static class DailyCloseCalculator
    {
        public sealed class SaleRecord
        {
            public string Status;            // completed | voided ...
            public decimal TotalAmount;
            public string PaymentMethod;     // single-method fallback for web-POS sales
            public List<(string Method, decimal Amount)> Payments = new List<(string, decimal)>();
        }

        public sealed class Result
        {
            public decimal ExpectedCash;
            public decimal SalesTotal;
            public int SaleCount;
            public decimal CashIn;
            public decimal OpeningFloat;
            /// <summary>Cash handed back out of the drawer for returns in this shift
            /// (net of undone returns). Zero when the source was unreadable.</summary>
            public decimal CashReturned;
            /// <summary>Cash collected against customer debt in this shift.
            /// Zero when the source was unreadable.</summary>
            public decimal DebtCashCollected;
            public bool CashReturnedKnown;
            public bool DebtCashKnown;
            /// <summary>False when a movement source was unreadable, so ExpectedCash
            /// may be off by that movement and must not be shown as exact.</summary>
            public bool ExpectedCashComplete { get { return CashReturnedKnown && DebtCashKnown; } }
            public decimal? ClosingCash;
            public decimal? Difference { get { return ClosingCash.HasValue ? ClosingCash.Value - ExpectedCash : (decimal?)null; } }
        }

        /// <summary>
        /// Cross-check the device journal's return cash against the server's
        /// open_shift_cash_returned. That server figure sums EVERY open shift of
        /// the merchant (984: closed_at IS NULL, no shift id), and nothing in the
        /// schema limits a merchant to one open shift - the only unique index
        /// (442) is per staff member and excludes owner shifts (opened_by_staff
        /// NULL), a state 1115 names as reachable. So the server figure must
        /// never replace this shift's journal figure: another open shift's
        /// returns would be subtracted from this drawer. It is a warning only.
        /// Returns: 0 = agrees, 1 = server sees more, -1 = server sees less.
        /// </summary>
        public static int ReturnsCrossCheck(decimal journalCashReturned, decimal serverOpenShiftsCashReturned)
        {
            if (serverOpenShiftsCashReturned > journalCashReturned) return 1;
            if (serverOpenShiftsCashReturned < journalCashReturned) return -1;
            return 0;
        }

        public static Result Compute(decimal openingFloat, IEnumerable<SaleRecord> sales, decimal? closingCash)
        {
            return Compute(openingFloat, sales, closingCash, 0m, 0m);
        }

        public static Result Compute(decimal openingFloat, IEnumerable<SaleRecord> sales, decimal? closingCash,
            decimal? cashReturned, decimal? debtCashCollected)
        {
            var completed = (sales ?? Enumerable.Empty<SaleRecord>()).Where(s => s.Status == "completed").ToList();
            decimal cashFromPayments = completed.SelectMany(s => s.Payments)
                .Where(p => p.Method == "cash").Sum(p => p.Amount);
            decimal cashFromSingleMethod = completed
                .Where(s => s.Payments.Count == 0 && s.PaymentMethod == "cash")
                .Sum(s => s.TotalAmount);
            var cashIn = cashFromPayments + cashFromSingleMethod;
            return new Result
            {
                OpeningFloat = openingFloat,
                CashIn = cashIn,
                SalesTotal = completed.Sum(s => s.TotalAmount),
                SaleCount = completed.Count,
                CashReturned = cashReturned ?? 0m,
                DebtCashCollected = debtCashCollected ?? 0m,
                CashReturnedKnown = cashReturned.HasValue,
                DebtCashKnown = debtCashCollected.HasValue,
                ExpectedCash = openingFloat + cashIn - (cashReturned ?? 0m) + (debtCashCollected ?? 0m),
                ClosingCash = closingCash,
            };
        }
    }
}
