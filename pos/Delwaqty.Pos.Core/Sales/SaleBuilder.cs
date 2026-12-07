using System;
using System.Collections.Generic;
using System.Linq;

namespace Delwaqty.Pos.Core.Sales
{
    public sealed class SaleLine
    {
        public string ProductId;       // null for quick lines not in the store's products
        public string Name;
        public decimal Qty;
        public decimal UnitPrice;
        public decimal DiscountAmount;
        public bool IsWeightBased;

        public decimal Total
        {
            get { return Math.Round(Qty * UnitPrice - DiscountAmount, 2, MidpointRounding.AwayFromZero); }
        }
    }

    public sealed class Payment
    {
        public string Method;   // cash | card | wallet | deferred
        public decimal Amount;
        /// <summary>The InstaPay / Vodafone Cash transfer number the cashier read off the customer's phone.</summary>
        public string TransferRef;
        /// <summary>A transfer number the cashier typed but the server would
        /// refuse (outside 6..64): kept on the payment so the receipt and the
        /// local journal show it was dropped, instead of silently losing it.</summary>
        public string DroppedTransferRef;
        /// <summary>This PC's file with the customer's transfer picture, until it reaches the server.</summary>
        public string ProofFile;

        public Payment(string method, decimal amount) { Method = method; Amount = amount; }
    }

    /// <summary>
    /// Offline sale math. Totals are computed on the client exactly as the server
    /// expects them in cashier_sync_push's 'sale' op (migration 340).
    /// </summary>
    public sealed class SaleBuilder
    {
        // Must mirror the pos_sale_payments CHECK constraint exactly
        // (migration 340, widened by 347): anything else fails server-side.
        public static readonly IReadOnlyCollection<string> AllowedMethods =
            new List<string> { "cash", "instapay", "vodafone_cash", "card", "deferred" };

        private static readonly HashSet<string> Methods =
            new HashSet<string>(AllowedMethods);

        private readonly List<SaleLine> _lines = new List<SaleLine>();
        private readonly List<Payment> _payments = new List<Payment>();

        public decimal DiscountAmount { get; private set; }
        public string CustomerId { get; set; }
        public string CustomerName { get; set; }
        public string Notes { get; set; }
        public string ShiftId { get; set; }

        public IReadOnlyList<SaleLine> Lines { get { return _lines; } }
        public IReadOnlyList<Payment> Payments { get { return _payments; } }

        public void AddLine(SaleLine line)
        {
            if (line == null) throw new ArgumentNullException("line");
            if (line.Qty <= 0) throw new ArgumentOutOfRangeException("line.Qty");
            if (line.UnitPrice < 0) throw new ArgumentOutOfRangeException("line.UnitPrice");
            if (string.IsNullOrWhiteSpace(line.Name)) throw new ArgumentException("line.Name required");
            _lines.Add(line);
        }

        /// <summary>A discount never exceeds the subtotal: the server clamps it
        /// the same way (631), so a bigger number here would only ever be a
        /// display lie until the sync corrects it.</summary>
        public void SetDiscount(decimal amount)
        {
            if (amount < 0) throw new ArgumentOutOfRangeException("amount");
            var clamped = amount > Subtotal ? Subtotal : amount;
            DiscountAmount = Math.Round(clamped, 2, MidpointRounding.AwayFromZero);
        }

        public void AddPayment(string method, decimal amount)
        {
            // The two states the owner named on 8 December that are refused here,
            // at entry, before anything is recorded: a method the app does not know
            // and a payment line of zero. Both used to surface as an English
            // ArgumentException inside an Arabic wrapper.
            if (!Methods.Contains(method))
                throw new SaleEntryRefused(SaleEntryCodes.UnknownMethod,
                    "طريقة الدفع دي مش معروفة للتطبيق. اختار كاش أو إنستاباي أو فودافون كاش أو كارت أو آجل.");
            if (amount <= 0)
                throw new SaleEntryRefused(SaleEntryCodes.PaymentZeroRow,
                    "الدفعة لازم تكون أكبر من صفر. اكتب المبلغ أو امسح الدفعة.");
            _payments.Add(new Payment(method, Math.Round(amount, 2, MidpointRounding.AwayFromZero)));
        }

        public decimal Subtotal
        {
            get { return Math.Round(_lines.Sum(l => l.Total), 2, MidpointRounding.AwayFromZero); }
        }

        public decimal Total
        {
            get
            {
                var t = Subtotal - DiscountAmount;
                return t < 0 ? 0 : Math.Round(t, 2, MidpointRounding.AwayFromZero);
            }
        }

        public void RemoveLineAt(int index) { _lines.RemoveAt(index); }

        /// <summary>
        /// Attach the transfer reference and/or the customer's picture to the last payment
        /// of that method. Only the two transfer methods carry them (owner decision: a
        /// cash or card payment has no transfer number), and the reference is trimmed and
        /// length-checked here, so the till never sends the server something it refuses.
        /// </summary>
        public string AttachTransfer(string method, string transferRef, string proofFile)
        {
            var p = _payments.FindLast(x => string.Equals(x.Method, method, StringComparison.Ordinal));
            if (p == null) return "no such payment";
            var isTransfer = method == "instapay" || method == "vodafone_cash";
            var r = (transferRef ?? "").Trim();
            if (r.Length > 0)
            {
                if (!isTransfer) return "المرجع متاح لإنستاباي وفودافون كاش فقط";
                if (r.Length < 6 || r.Length > 64) return "رقم العملية يجب أن يكون من 6 إلى 64 حرفا";
            }
            if (!string.IsNullOrWhiteSpace(proofFile) && !isTransfer) return "الصورة متاحة لإنستاباي وفودافون كاش فقط";
            if (r.Length > 0) p.TransferRef = r;
            if (!string.IsNullOrWhiteSpace(proofFile)) p.ProofFile = proofFile.Trim();
            return null;
        }

        /// <summary>Keep a rejected transfer reference on its payment: the
        /// receipt prints it as rejected and the local journal (which
        /// serialises payments with their fields) keeps it too.</summary>
        public void NoteDroppedTransferRef(string method, string reference)
        {
            var p = _payments.FindLast(x => string.Equals(x.Method, method, StringComparison.Ordinal));
            if (p != null) p.DroppedTransferRef = (reference ?? "").Trim();
        }

        public void RemovePaymentAt(int index) { _payments.RemoveAt(index); }

        public void ClearPayments() { _payments.Clear(); }

        public decimal PaidAmount
        {
            get
            {
                return Math.Round(_payments.Where(p => p.Method != "deferred").Sum(p => p.Amount),
                    2, MidpointRounding.AwayFromZero);
            }
        }

        public decimal DeferredAmount
        {
            get { return Math.Round(Total - PaidAmount, 2, MidpointRounding.AwayFromZero); }
        }

        /// <summary>Reset to an empty sale (new transaction without losing settings).</summary>
        public void Reset()
        {
            _lines.Clear();
            _payments.Clear();
            DiscountAmount = 0;
            CustomerId = null;
            CustomerName = null;
            Notes = null;
        }

        /// <summary>Validate and auto-balance: adds a cash payment for any uncovered remainder.</summary>
        public void Close()
        {
            if (_lines.Count == 0) throw new InvalidOperationException("sale has no lines");
            var remainder = DeferredAmount;
            var declaredDeferred = _payments.Where(p => p.Method == "deferred").Sum(p => p.Amount);
            // Only a sale that actually declares a deferred part can have too much of
            // it. Without this guard an overpayment - cash 150 on a 100 bill, no
            // deferred part at all - took remainder negative and fired this branch,
            // telling the owner his deferred amount was too large when he had not
            // deferred anything.
            if (declaredDeferred > 0 && declaredDeferred > remainder + 0.001m)
                throw new SaleEntryRefused(SaleEntryCodes.DeferredAboveTotal,
                    "المبلغ الآجل أكبر من الباقي على الفاتورة. قلّل المبلغ الآجل أو سجّل الفرق كاش.");
            if (remainder > 0)
            {
                if (declaredDeferred > 0 || CustomerId != null)
                {
                    if (CustomerId == null)
                        throw new SaleEntryRefused(SaleEntryCodes.CustomerRequired,
                            "البيع الآجل محتاج عميل مسجّل. اختار العميل أو سجّل الباقي كاش.");
                    if (remainder > declaredDeferred + 0.001m)
                        _payments.Add(new Payment("deferred", remainder));
                }
                else
                {
                    _payments.Add(new Payment("cash", remainder));
                }
            }
            // Exact, in both directions, no tolerance. Both sides of this comparison are
            // decimals summed from decimals, so a one-piastre difference is a real
            // difference and never arithmetic noise - a tolerance here could only ever
            // swallow a real mismatch. The server's payment-sum guard (1120) refuses any
            // excess, and a client that is more forgiving than the server records sales
            // that cannot upload, which is the one thing the owner's rule of 8 December
            // forbids. The 0.011 this replaces was in the file from the commit that
            // created it, with no comment, deciding whether money was accepted.
            //
            // The message names the difference in piastres so the operator can fix it
            // in one tap: a bare refusal at the counter, with a customer waiting, is how
            // a till gets worked around.
            var paid = _payments.Sum(p => p.Amount);
            if (paid != Total)
            {
                var diff = Math.Abs(paid - Total).ToString("0.00", System.Globalization.CultureInfo.InvariantCulture);
                if (paid > Total)
                    throw new SaleEntryRefused(SaleEntryCodes.PaymentOver,
                        "الدفعات المسجّلة أكبر من إجمالي الفاتورة بـ " + diff + " جنيه. عدّل مبلغ الدفعة أو امسحها وسجّلها من جديد.");
                throw new SaleEntryRefused(SaleEntryCodes.PaymentShort,
                    "الدفعات أقل من إجمالي الفاتورة بـ " + diff + " جنيه. سجّل الفرق أو امسح الدفعة وسجّلها صح.");
            }
        }
    }
}
