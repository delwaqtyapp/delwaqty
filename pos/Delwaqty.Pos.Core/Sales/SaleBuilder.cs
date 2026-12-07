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
        /// <summary>
        /// What one unit is: kg, g, litre, pack, or null for a piece. The line's money does
        /// not depend on it - Qty is already a decimal and the total is rounded once - but the
        /// receipt and the cart have to say "0.75 كجم × 340" instead of "1 × 340", and the
        /// server's line jsonb carries the same word so nothing has to guess later.
        /// </summary>
        public string Unit;

        /// <summary>kg and g are sold by weight; everything else is a count.</summary>
        public static bool IsWeightUnit(string unit)
        {
            var u = (unit ?? "").Trim().ToLowerInvariant();
            return u == "kg" || u == "g";
        }

        /// <summary>The Arabic word for the unit, for the cart and the receipt.</summary>
        public string UnitLabel
        {
            get
            {
                switch ((Unit ?? "").Trim().ToLowerInvariant())
                {
                    case "kg": return "كجم";
                    case "g": return "جم";
                    case "litre": return "لتر";
                    case "pack": return "عبوة";
                    default: return "";
                }
            }
        }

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

        /// <summary>
        /// Three decimals on a weighed line - the precision the stock movement and the server
        /// are stored at. A quantity the ledger cannot represent is a quantity a return cannot
        /// fully reverse: sell 0.3333 kg and return 0.3333, and if storage keeps three places
        /// the return leaves a 0.0003 remainder nothing can ever close. So the sale is rounded
        /// at the line, once, before anything is priced from it - and a weight that rounds to
        /// nothing is refused rather than sold as zero.
        /// </summary>
        public const int WeightQtyDecimals = 3;

        /// <summary>
        /// The one rule for a weighed quantity, called by the entry points and by AddLine:
        /// round to the stored precision, and report false when what is left is not a sale.
        /// Callers refuse the line at the field; AddLine's throw is the backstop for a caller
        /// that forgot.
        /// </summary>
        public static bool TryRoundWeight(decimal qty, out decimal rounded)
        {
            rounded = Math.Round(qty, WeightQtyDecimals, MidpointRounding.AwayFromZero);
            return rounded > 0m;
        }

        public void AddLine(SaleLine line)
        {
            if (line == null) throw new ArgumentNullException("line");
            if (line.Qty <= 0) throw new ArgumentOutOfRangeException("line.Qty");
            if (line.UnitPrice < 0) throw new ArgumentOutOfRangeException("line.UnitPrice");
            if (string.IsNullOrWhiteSpace(line.Name)) throw new ArgumentException("line.Name required");
            if (line.IsWeightBased)
            {
                decimal rounded;
                // The guard is a backstop, not the place the cashier meets this rule. Every
                // entry point calls TryRoundWeight BEFORE it builds the line, so a weight too
                // small to be a sale is refused at the field with a message - never thrown
                // mid-build, where it would take a half-finished cart away from someone
                // standing at a till with a customer.
                if (!TryRoundWeight(line.Qty, out rounded))
                    throw new ArgumentOutOfRangeException("line.Qty", "a weight that rounds to zero is not a sale");
                line.Qty = rounded;
            }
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
            if (!Methods.Contains(method)) throw new ArgumentException("unknown method " + method);
            if (amount <= 0) throw new ArgumentOutOfRangeException("amount");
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
            if (declaredDeferred > remainder + 0.001m)
                throw new InvalidOperationException("deferred exceeds uncovered remainder");
            if (remainder > 0)
            {
                if (declaredDeferred > 0 || CustomerId != null)
                {
                    if (CustomerId == null)
                        throw new InvalidOperationException("deferred sale requires a customer");
                    if (remainder > declaredDeferred + 0.001m)
                        _payments.Add(new Payment("deferred", remainder));
                }
                else
                {
                    _payments.Add(new Payment("cash", remainder));
                }
            }
            if (Math.Abs(_payments.Sum(p => p.Amount) - Total) > 0.011m)
                throw new InvalidOperationException("payments do not cover total");
        }
    }
}
