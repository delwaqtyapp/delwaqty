using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// One cart row. Name/Qty/UnitPrice are PROPERTIES, never fields: WPF
    /// bindings only see properties, so field-backed columns rendered as
    /// blank rows showing only the line total, and direct cell edits of
    /// qty/price silently did nothing (internal test 2026-12-11, defect 2;
    /// the same rule PullApplier already documents). PropertyChanged lets
    /// the grid repaint Total and lets SaleBuilder re-clamp the bill
    /// discount the moment a line shrinks under it (defect 4).
    /// </summary>
    public sealed class SaleLine : INotifyPropertyChanged
    {
        public event PropertyChangedEventHandler PropertyChanged;

        private string _productId;
        private string _name;
        private decimal _qty;
        private decimal _unitPrice;
        private decimal _discountAmount;
        private bool _isWeightBased;
        private string _unit;
        private bool _declaredMedicine;

        // null for quick lines not in the store's products
        public string ProductId
        {
            get { return _productId; }
            set { if (_productId != value) { _productId = value; Raise("ProductId"); } }
        }

        public string Name
        {
            get { return _name; }
            set
            {
                // A blanked name cell keeps the old name: the receipt and the
                // sync payload both require one (AddLine enforces it too).
                if (string.IsNullOrWhiteSpace(value) || _name == value) { Raise("Name"); return; }
                _name = value;
                Raise("Name");
            }
        }

        public decimal Qty
        {
            get { return _qty; }
            set
            {
                // Direct grid edits land here. A zero/negative qty is not a
                // sale line (removing the row is); keep the old value and
                // repaint the cell instead of corrupting the totals.
                if (value <= 0 || _qty == value) { Raise("Qty"); Raise("Total"); return; }
                _qty = value;
                Raise("Qty");
                Raise("Total");
            }
        }

        public decimal UnitPrice
        {
            get { return _unitPrice; }
            set
            {
                if (value < 0 || _unitPrice == value) { Raise("UnitPrice"); Raise("Total"); return; }
                _unitPrice = value;
                Raise("UnitPrice");
                Raise("Total");
            }
        }

        public decimal DiscountAmount
        {
            get { return _discountAmount; }
            set
            {
                if (_discountAmount == value) return;
                _discountAmount = value;
                Raise("DiscountAmount");
                Raise("Total");
            }
        }

        /// <summary>
        /// The unit this line is sold in - "kg", "g", "litre", "piece", "pack" - taken from the product
        /// when the line comes from the catalogue, and null for a quick line the till invented.
        ///
        /// It is what lets the receipt name the right unit. IsWeightBased alone cannot: it is the till's
        /// reading of the QUANTITY (a fractional ring marks the line measured), so a litre of oil rung
        /// as 0.5 was labelled كجم on the slip - wrong on the one part the customer takes home.
        /// </summary>
        public string Unit
        {
            get { return _unit; }
            set { if (_unit != value) { _unit = value; Raise("Unit"); } }
        }

        public bool IsWeightBased
        {
            get { return _isWeightBased; }
            set { if (_isWeightBased != value) { _isWeightBased = value; Raise("IsWeightBased"); } }
        }

        /// <summary>Cashier declared this line a medicine/prescription item.</summary>
        public bool DeclaredMedicine
        {
            get { return _declaredMedicine; }
            set { if (_declaredMedicine != value) { _declaredMedicine = value; Raise("DeclaredMedicine"); } }
        }

        public decimal Total
        {
            get { return Math.Round(Qty * UnitPrice - DiscountAmount, 2, MidpointRounding.AwayFromZero); }
        }

        private void Raise(string property)
        {
            var handler = PropertyChanged;
            if (handler != null) handler(this, new PropertyChangedEventArgs(property));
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

        /// <summary>
        /// Whether this shop's pharmacy license proof is currently approved
        /// (1355), asked at AddLine and again at Close. Null, or a provider
        /// that throws, means not licensed: the medicine gate fails closed
        /// and the server has the last word either way.
        /// </summary>
        public Func<bool> PharmacyLicensedProvider { get; set; }

        private bool PharmacyLicensed()
        {
            try { return PharmacyLicensedProvider != null && PharmacyLicensedProvider(); }
            catch { return false; }
        }

        public IReadOnlyList<SaleLine> Lines { get { return _lines; } }
        public IReadOnlyList<Payment> Payments { get { return _payments; } }

        public void AddLine(SaleLine line)
        {
            if (line == null) throw new ArgumentNullException("line");
            if (line.Qty <= 0) throw new ArgumentOutOfRangeException("line.Qty");
            if (line.UnitPrice < 0) throw new ArgumentOutOfRangeException("line.UnitPrice");
            if (string.IsNullOrWhiteSpace(line.Name)) throw new ArgumentException("line.Name required");
            // A medicine never rings as a generic/quick line (MedicineGate):
            // without an approved pharmacy license proof it does not ring
            // at all; with one it rings as medicine and the server re-checks.
            MedicineGate.RefuseIfMedicine(line.DeclaredMedicine, PharmacyLicensed(), line.Name);
            line.PropertyChanged += OnLineChanged;
            _lines.Add(line);
            ClampDiscount();
        }

        /// <summary>Any cart change that can shrink the subtotal — qty or
        /// price edited in the grid, BumpQty, a line discount — re-clamps
        /// the bill discount at once (defect 4). Without this the discount
        /// stayed larger than the bill after a removal/shrink, the receipt
        /// printed it whole, and adding a line later revived it.</summary>
        private void OnLineChanged(object sender, PropertyChangedEventArgs e)
        {
            if (e.PropertyName == "Qty" || e.PropertyName == "UnitPrice" ||
                e.PropertyName == "DiscountAmount" || e.PropertyName == "Total")
                ClampDiscount();
        }

        /// <summary>The discount never exceeds the current subtotal, at
        /// every moment — not only when it was typed (SetDiscount).</summary>
        private void ClampDiscount()
        {
            var cap = Subtotal < 0 ? 0 : Subtotal;
            if (DiscountAmount > cap)
                DiscountAmount = Math.Round(cap, 2, MidpointRounding.AwayFromZero);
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

        public void RemoveLineAt(int index)
        {
            _lines[index].PropertyChanged -= OnLineChanged;
            _lines.RemoveAt(index);
            ClampDiscount();
        }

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
            foreach (var line in _lines) line.PropertyChanged -= OnLineChanged;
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
            // The medicine gate holds at Close too, not only at AddLine:
            // SaleLine is a live mutable row (DeclaredMedicine/Name setters
            // stay open after AddLine), so a line declared or renamed into
            // a medicine after it entered the cart must still be refused
            // before any payment is added or the receipt is built.
            foreach (var line in _lines)
                MedicineGate.RefuseIfMedicine(line.DeclaredMedicine, PharmacyLicensed(), line.Name);
            // Last line of defence before the op and the receipt are built
            // from these numbers: whatever path mutated the cart, the
            // printed/synced discount fits the bill it is printed on.
            ClampDiscount();
            // A CUSTOMER IS NOT A PAYMENT METHOD.
            //
            // This used to read `if (declaredDeferred > 0 || CustomerId != null)` and route the
            // uncovered remainder to deferred whenever a customer was attached. A cashier who
            // picked a customer for the name, typed 20 of a 25 bill and pressed confirm booked 5
            // as debt against a person who was never told they owed it - reachable offline, in
            // Core, with no network in it. A drawer that does not balance can be reconciled; a
            // customer who was never asked cannot be un-owed.
            //
            // So: debt exists only where the cashier declared it, by choosing آجل and entering
            // the amount. Everything else that is uncovered is recorded as cash, always, with or
            // without a customer. The confirm prompt in PaymentDialog names that cash before the
            // sale closes when it is a pound or more (CashAutoBalance), so the cashier sees what
            // is about to be recorded instead of meeting it at the close of day.
            var remainder = DeferredAmount;
            var declaredDeferred = DeclaredDeferred();
            if (declaredDeferred > remainder + 0.001m)
                throw new InvalidOperationException("deferred exceeds uncovered remainder");
            if (declaredDeferred > 0 && CustomerId == null)
                throw new InvalidOperationException("deferred sale requires a customer");
            // The part of the remainder that is still uncovered - the declared deferred amount is
            // already inside the remainder, so adding the whole remainder would count the
            // deferral twice (a 100 bill with 99.99 deferred closed at 199.99 and was refused as
            // an overpayment). What is uncovered now goes to cash, never to more debt.
            var uncovered = remainder - declaredDeferred;
            if (uncovered > 0.001m)
                _payments.Add(new Payment("cash", uncovered));
            if (Math.Abs(_payments.Sum(p => p.Amount) - Total) > 0.011m)
                throw new InvalidOperationException("payments do not cover total");
        }

        /// <summary>
        /// The cash Close() is about to record that nobody handed over, when it is at or above
        /// one pound. Null when Close() will auto-balance nothing, or will auto-balance less than
        /// a pound: below a pound the prompt would fire on rounding noise and the cashier would
        /// learn to dismiss it without reading.
        ///
        /// It is the same number Close() adds, computed by the same rule, because a prompt that
        /// describes something other than what the code does is worse than no prompt.
        /// </summary>
        public decimal? CashAutoBalance()
        {
            var uncovered = Math.Round(DeferredAmount - DeclaredDeferred(), 2, MidpointRounding.AwayFromZero);
            return uncovered >= CashAutoBalancePromptThreshold ? uncovered : (decimal?)null;
        }

        /// <summary>The smallest auto-balanced cash amount the confirm prompt names, in pounds.</summary>
        public const decimal CashAutoBalancePromptThreshold = 1m;

        /// <summary>The credit the cashier declared by choosing آجل. The only source of debt.</summary>
        private decimal DeclaredDeferred()
        {
            return _payments.Where(p => p.Method == "deferred").Sum(p => p.Amount);
        }
    }
}
