using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Split-payment entry. Cash/InstaPay/Vodafone Cash/card cover the total;
    /// the آجل remainder requires a customer (debt ledger). Confirm closes the
    /// SaleBuilder (it auto-balances any remainder to cash, or to deferred
    /// when a customer is set).
    /// </summary>
    public partial class PaymentDialog : Window
    {
        private readonly SaleBuilder _sale;
        private readonly Func<IEnumerable<PullApplier.PosCustomer>> _customers;
        private readonly string _dataDir;       // the shop's own folder for the proof copy
        private string _proofPath;              // this PC's copy of the customer's transfer picture
        private string _lastTransferMethod;     // the transfer payment the proof belongs to

        public PaymentDialog(SaleBuilder sale, Func<IEnumerable<PullApplier.PosCustomer>> customers,
                             string dataDir = null)
        {
            InitializeComponent();
            _sale = sale;
            _customers = customers;
            _dataDir = string.IsNullOrEmpty(dataDir)
                ? Delwaqty.Pos.Core.Sync.AppPaths.DataDir() : dataDir;
            Refresh();
        }

        private void Refresh()
        {
            TotalText.Text = MoneyText.Money(_sale.Total);
            PaidText.Text = MoneyText.Money(_sale.PaidAmount);
            RemainText.Text = MoneyText.Money(_sale.DeferredAmount);
            var labels = _sale.Payments
                .Select(p => ReceiptBuilder.MethodLabel(p.Method) + "  " + MoneyText.Money(p.Amount))
                .ToList();
            PaymentsList.ItemsSource = labels;
            if (!string.IsNullOrEmpty(_sale.CustomerName))
                Title = "الدفع - العميل: " + _sale.CustomerName;

            // Confirm closes the sale whatever is in the box: SaleBuilder.Close
            // adds a cash payment for any uncovered remainder. That is the fast
            // path a cashier wants, and it is invisible unless it is said, so it
            // is said here and only when there is something left to cover.
            var remainder = _sale.DeferredAmount;
            if (remainder > 0)
            {
                CashNote.Text = "لو ختمت البيع كده، الباقي " + MoneyText.Money(remainder) +
                    " ج.م هيتسجل كاش.";
                CashNote.Visibility = Visibility.Visible;
            }
            else
            {
                CashNote.Visibility = Visibility.Collapsed;
            }

            // Nothing selected, nothing to delete: the button was live in the
            // empty state and did nothing when pressed.
            RemoveButton.IsEnabled = PaymentsList.SelectedIndex >= 0;
        }

        private void PaymentsList_SelectionChanged(object sender, System.Windows.Controls.SelectionChangedEventArgs e)
        {
            if (RemoveButton != null) RemoveButton.IsEnabled = PaymentsList.SelectedIndex >= 0;
        }

        /// <summary>Pick the customer's transfer picture and keep a private copy for the upload.</summary>
        private void AttachProof_Click(object sender, RoutedEventArgs e)
        {
            var method = TransferMethod();
            if (method == null)
            {
                MessageBox.Show(this, "أضف دفعة إنستاباي أو فودافون كاش أولا.", "الدفع",
                    MessageBoxButton.OK, MessageBoxImage.Information);
                return;
            }
            var dlg = new Microsoft.Win32.OpenFileDialog
            {
                Title = "صورة تحويل العميل",
                Filter = "صور|*.jpg;*.jpeg;*.png",
                CheckFileExists = true,
            };
            if (dlg.ShowDialog(this) != true) return;
            var problem = Delwaqty.Pos.Core.Sync.PaymentProofSync.CheckFile(dlg.FileName);
            if (problem != null)
            {
                MessageBox.Show(this, problem, "الدفع", MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            try
            {
                var dir = System.IO.Path.Combine(_dataDir, "proofs");
                System.IO.Directory.CreateDirectory(dir);
                var target = System.IO.Path.Combine(dir, Guid.NewGuid().ToString("N") +
                                                    System.IO.Path.GetExtension(dlg.FileName).ToLowerInvariant());
                System.IO.File.Copy(dlg.FileName, target, true);
                _proofPath = target;
                _lastTransferMethod = method;
                ProofName.Text = "تم إرفاق الصورة";
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, "تعذر إرفاق الصورة: " + ex.Message, "الدفع",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }

        /// <summary>The method the reference and the picture belong to, or null when none was added.</summary>
        private string TransferMethod()
        {
            for (var i = _sale.Payments.Count - 1; i >= 0; i--)
            {
                var m = _sale.Payments[i].Method;
                if (m == "instapay" || m == "vodafone_cash") return m;
            }
            return null;
        }

        private void AddAmount(string method)
        {
            var remainder = _sale.Total - _sale.Payments.Sum(p => p.Amount);
            if (remainder <= 0) return;
            var amount = InputDialog.AskAmount(this, ReceiptBuilder.MethodLabel(method),
                "المبلغ (" + ReceiptBuilder.MethodLabel(method) + "):", MoneyText.Money(remainder));
            if (!amount.HasValue || amount.Value <= 0) return;
            var tendered = amount.Value;
            if (method == "cash" && tendered > remainder)
            {
                // Cash handed over exceeds what is due: record only the amount due
                // (the server rejects overpayment) and tell the cashier the change.
                var change = Math.Round(tendered - remainder, 2, MidpointRounding.AwayFromZero);
                MessageBox.Show(this, "الباقي للعميل: " + MoneyText.Money(change), "الدفع",
                    MessageBoxButton.OK, MessageBoxImage.Information);
                tendered = remainder;
            }
            else if (method != "cash" && tendered > remainder)
            {
                // A transfer, a card or a deferred amount never gives change:
                // an overpayment here used to reach Close() and die there with
                // an English error. Refuse it at entry, in Arabic, before
                // anything is recorded.
                MessageBox.Show(this, "المبلغ أكبر من المطلوب (" + MoneyText.Money(remainder) +
                    "). التحويل والكارت والآجل لا يرجّعوا باقي — اكتب المبلغ المطلوب بالظبط.",
                    "الدفع", MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            try { _sale.AddPayment(method, tendered); }
            catch (ArgumentException ex)
            {
                MessageBox.Show(this, ex.Message, "الدفع", MessageBoxButton.OK, MessageBoxImage.Warning);
            }
            Refresh();
        }

        private void AddCash(object s, RoutedEventArgs e) { AddAmount("cash"); }
        private void AddInstaPay(object s, RoutedEventArgs e) { AddAmount("instapay"); }
        private void AddVodafone(object s, RoutedEventArgs e) { AddAmount("vodafone_cash"); }
        private void AddCard(object s, RoutedEventArgs e) { AddAmount("card"); }

        private void AddDeferred(object s, RoutedEventArgs e)
        {
            if (string.IsNullOrEmpty(_sale.CustomerId) && string.IsNullOrEmpty(_sale.CustomerName))
            {
                var dlg = new CustomerDialog(_customers()) { Owner = this };
                if (dlg.ShowDialog() != true) return;
                if (dlg.Selected != null)
                {
                    _sale.CustomerId = dlg.Selected.Id;
                    _sale.CustomerName = dlg.Selected.Name;
                }
                else
                {
                    // New customer created in the dialog (#118): assign the
                    // stable client id NOW so the deferred sale closes and
                    // references it; MainWindow enqueues the customer op with
                    // this id and the server resolves it on sync.
                    NewCustomerClientId = Guid.NewGuid().ToString();
                    _sale.CustomerId = NewCustomerClientId;
                    _sale.CustomerName = dlg.NewCustomerName;
                    NewCustomer = dlg;
                }
            }
            AddAmount("deferred");
        }

        /// <summary>Non-null when the payer is a new customer that must be enqueued.</summary>
        public CustomerDialog NewCustomer { get; private set; }

        /// <summary>The stable client id of the new customer (the customer op id).</summary>
        public string NewCustomerClientId { get; private set; }

        private void RemovePayment(object s, RoutedEventArgs e)
        {
            var idx = PaymentsList.SelectedIndex;
            if (idx < 0 || idx >= _sale.Payments.Count) return;
            _sale.RemovePaymentAt(idx);
            Refresh();
        }

        private void Confirm_Click(object sender, RoutedEventArgs e)
        {
            // The reference and the picture are attached to the transfer payment they
            // belong to, and refused here if the till would send the server something it
            // rejects - before the sale is closed, never after.
            var transfer = TransferMethod();
            var reference = (TransferRefBox == null ? null : TransferRefBox.Text) ?? "";
            // A transfer sale is never blocked by its proof. An odd-looking number gets one
            // question; if the cashier goes on, the sale closes without a reference — but
            // the number is kept on the payment and printed on the receipt as rejected,
            // so it never silently vanishes.
            reference = reference.Trim();
            string droppedRef = null;
            if (transfer != null && reference.Length > 0 && (reference.Length < 6 || reference.Length > 64))
            {
                if (MessageBox.Show(this, "رقم العملية اللي كتبته (" + reference + ") مش مظبوط — لازم من 6 لـ 64 حرف.\n" +
                        "لو كمّلت، البيع هيتقفل من غير رقم عملية، والرقم هيتسجّل في الفاتورة كـ \"غير مألوف\".",
                        "الدفع",
                        MessageBoxButton.YesNo, MessageBoxImage.Question) != MessageBoxResult.Yes)
                    return;
                droppedRef = reference;
                reference = "";
            }
            if (transfer != null && (reference.Trim().Length > 0 || _proofPath != null))
            {
                var error = _sale.AttachTransfer(transfer, reference, _proofPath);
                if (error != null)
                {
                    MessageBox.Show(this, error, "الدفع", MessageBoxButton.OK, MessageBoxImage.Warning);
                    return;
                }
            }
            if (transfer != null && droppedRef != null) _sale.NoteDroppedTransferRef(transfer, droppedRef);
            try { _sale.Close(); }
            catch (InvalidOperationException ex)
            {
                MessageBox.Show(this, "لا يمكن إتمام البيع: " + ex.Message, "الدفع",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            DialogResult = true;
            Close();
        }

        private void Cancel_Click(object sender, RoutedEventArgs e) { DialogResult = false; Close(); }

        /// <summary>
        /// A sale that never happened must not leave the customer's transfer picture on
        /// this PC: the copy goes when the dialog closes without a confirmed sale.
        /// </summary>
        protected override void OnClosed(EventArgs e)
        {
            if (DialogResult != true && !string.IsNullOrEmpty(_proofPath))
            {
                try { if (System.IO.File.Exists(_proofPath)) System.IO.File.Delete(_proofPath); }
                catch (System.IO.IOException) { }
            }
            base.OnClosed(e);
        }
    }
}
