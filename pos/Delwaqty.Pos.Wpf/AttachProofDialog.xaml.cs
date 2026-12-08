using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Attach a transfer reference / picture to a sale that already closed (670).
    /// The customer usually shows the screenshot AFTER the sale is confirmed, so the
    /// sale-time dialog cannot take it. Same queue as the sale-time path: the row is
    /// saved in payment_meta and the next sync pass uploads it; the server only ever
    /// fills empty columns, so a repeated attach can never overwrite what is already
    /// recorded. A half that is already on record (reference or picture) is shown
    /// and cannot be re-entered: the local save keeps the old value, so asking for
    /// a new one would silently do nothing.
    /// </summary>
    public partial class AttachProofDialog : Window
    {
        private sealed class Row
        {
            public LocalSalesLog.SalePayment Payment;
            public PaymentMetaStore.Entry Meta;

            public bool HasRef
            {
                get
                {
                    return !string.IsNullOrWhiteSpace(Payment.TransferRef) ||
                        (Meta != null && !string.IsNullOrWhiteSpace(Meta.TransferRef));
                }
            }

            public bool HasProof
            {
                get
                {
                    return !string.IsNullOrWhiteSpace(Payment.ProofFile) ||
                        (Meta != null && (!string.IsNullOrWhiteSpace(Meta.ProofLocal) ||
                                          !string.IsNullOrWhiteSpace(Meta.ProofServer)));
                }
            }

            public bool Complete { get { return HasRef && HasProof; } }

            public string Display
            {
                get
                {
                    var state = Complete ? "الإثبات مكتمل"
                        : HasRef ? "مرجع مسجل · بلا صورة"
                        : HasProof ? "صورة مرفقة · بلا مرجع"
                        : "بلا إثبات";
                    return ReceiptBuilder.MethodLabel(Payment.Method) + "  " +
                        MoneyText.Money(Payment.Amount) + "  ·  " + state;
                }
            }
        }

        private readonly string _opId;
        private readonly string _dataDir;       // the shop's own folder for the proof copy
        private readonly PaymentMetaStore _meta;
        private readonly List<Row> _rows;
        private string _proofPath;              // this PC's copy of the customer's transfer picture

        public AttachProofDialog(string opId, string shortId, string total, string customerName,
                                 List<LocalSalesLog.SalePayment> payments, PaymentMetaStore meta, string dataDir)
        {
            InitializeComponent();
            _opId = opId;
            _meta = meta;
            _dataDir = string.IsNullOrEmpty(dataDir)
                ? Delwaqty.Pos.Core.Sync.AppPaths.DataDir() : dataDir;
            Title = "إرفاق إثبات تحويل - فاتورة " + shortId;
            SaleLine.Text = "فاتورة " + shortId + " · الإجمالي " + total + " ج.م" +
                (string.IsNullOrEmpty(customerName) ? "" : " · العميل: " + customerName);
            _rows = payments
                .Select(p => new Row { Payment = p, Meta = meta.TryGet(opId, p.Index) })
                .ToList();
            PaymentsList.ItemsSource = _rows.Select(r => r.Display).ToList();
            PaymentsList.SelectedIndex = _rows.FindIndex(r => !r.Complete);
            if (PaymentsList.SelectedIndex < 0) PaymentsList.SelectedIndex = 0;
            RefreshSelection();
        }

        private Row Selected
        {
            get
            {
                var i = PaymentsList.SelectedIndex;
                return i < 0 || i >= _rows.Count ? null : _rows[i];
            }
        }

        /// <summary>The picked file and the typed reference belong to one payment:
        /// switching payments drops both, so a picture can never land on the wrong one.</summary>
        private void Payment_Changed(object sender, SelectionChangedEventArgs e)
        {
            DeleteProofCopy();
            _proofPath = null;
            ProofName.Text = "";
            TransferRefBox.Text = "";
            RefreshSelection();
        }

        private void RefreshSelection()
        {
            var row = Selected;
            if (row == null)
            {
                TransferRefBox.IsEnabled = false;
                ProofButton.IsEnabled = false;
                SaveButton.IsEnabled = false;
                HintText.Text = "";
                return;
            }
            TransferRefBox.IsEnabled = !row.HasRef;
            ProofButton.IsEnabled = !row.HasProof;
            SaveButton.IsEnabled = !row.Complete;
            HintText.Text = row.Complete
                ? "الإثبات مكتمل لهذه الدفعة: المرجع والصورة مسجلان، وبيترفعوا عند المزامنة لو لسه ما اترفعوش."
                : row.HasRef
                    ? "المرجع مسجل بالفعل — أرفق صورة التحويل بس، وبتترفع عند المزامنة."
                    : row.HasProof
                        ? "الصورة مرفقة بالفعل — أدخل رقم العملية بس، وبيتسجل عند المزامنة."
                        : "أدخل رقم العملية أو أرفق صورة التحويل (أو الاتنين)، وبيترفعوا عند المزامنة.";
        }

        /// <summary>Pick the customer's transfer picture and keep a private copy for the upload.</summary>
        private void AttachProof_Click(object sender, RoutedEventArgs e)
        {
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
                MessageBox.Show(this, problem, "إرفاق إثبات", MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            try
            {
                var dir = System.IO.Path.Combine(_dataDir, "proofs");
                System.IO.Directory.CreateDirectory(dir);
                var target = System.IO.Path.Combine(dir, Guid.NewGuid().ToString("N") +
                                                    System.IO.Path.GetExtension(dlg.FileName).ToLowerInvariant());
                System.IO.File.Copy(dlg.FileName, target, true);
                DeleteProofCopy();
                _proofPath = target;
                ProofName.Text = "تم إرفاق الصورة";
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, "تعذر إرفاق الصورة: " + ex.Message, "إرفاق إثبات",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }

        private void Save_Click(object sender, RoutedEventArgs e)
        {
            var row = Selected;
            if (row == null || row.Complete) return;
            // A reference the server would refuse is refused here, before anything
            // is queued — the server CHECK (670) would drop the whole call, and a
            // silently dropped reference is worse than one refused to the face.
            var reference = (TransferRefBox == null ? null : TransferRefBox.Text) ?? "";
            reference = reference.Trim();
            if (!row.HasRef && reference.Length > 0 && (reference.Length < 6 || reference.Length > 64))
            {
                MessageBox.Show(this, "رقم العملية يجب أن يكون من 6 إلى 64 حرفا", "إرفاق إثبات",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            if (string.IsNullOrWhiteSpace(reference) && _proofPath == null)
            {
                MessageBox.Show(this, "أدخل رقم العملية أو أرفق صورة التحويل", "إرفاق إثبات",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            _meta.Save(_opId, row.Payment.Index, row.Payment.Method, row.Payment.Amount,
                       row.HasRef ? null : reference, _proofPath);
            DialogResult = true;
            Close();
        }

        private void Cancel_Click(object sender, RoutedEventArgs e) { DialogResult = false; Close(); }

        /// <summary>
        /// A proof copy that is no longer referenced must not stay on this PC:
        /// delete it the same way OnClosed deletes an unsaved copy.
        /// </summary>
        private void DeleteProofCopy()
        {
            if (!string.IsNullOrEmpty(_proofPath))
            {
                try { if (System.IO.File.Exists(_proofPath)) System.IO.File.Delete(_proofPath); }
                catch (System.IO.IOException) { }
            }
        }

        /// <summary>
        /// A proof that was never saved must not leave the customer's transfer picture on
        /// this PC: the copy goes when the dialog closes without saving.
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
