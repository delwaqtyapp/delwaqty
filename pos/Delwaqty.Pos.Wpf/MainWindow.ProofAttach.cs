using System.Linq;
using System.Windows;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Post-sale transfer proof (670). Lives in its own partial file so the
    /// money-track freeze on MainWindow.xaml.cs (PMO D3, until 698/700 merge)
    /// is respected: no line of MainWindow.xaml.cs changes for this feature,
    /// only a button in MainWindow.xaml points at the handler here.
    /// </summary>
    public partial class MainWindow
    {
        /// <summary>
        /// Attach a transfer reference / picture to a sale that already closed,
        /// from the shift sales list. A voided sale takes no proof (there is
        /// nothing to prove), and a sale with no transfer payment has nothing
        /// to attach to. The dialog saves into payment_meta; the next sync
        /// pass uploads it, so the sale is never held back by a picture.
        /// </summary>
        private void AttachProof_Click(object sender, RoutedEventArgs e)
        {
            var row = ShiftSalesGrid.SelectedItem as ShiftSaleRow;
            if (row == null) { StatusText.Text = "اختر فاتورة أولاً"; return; }
            if (row.StatusAr == "ملغاة") { StatusText.Text = "الفاتورة ملغاة — لا يُرفق لها إثبات"; return; }
            var payments = _localDb.Sales.SalePayments(row.OpId)
                .Where(p => p.Method == "instapay" || p.Method == "vodafone_cash")
                .ToList();
            if (payments.Count == 0)
            {
                StatusText.Text = "الفاتورة بلا دفعة إنستاباي أو فودافون كاش";
                return;
            }
            var dlg = new AttachProofDialog(row.OpId, row.ShortId, row.Total, row.CustomerName,
                                            payments, _localDb.Outbox.PaymentMeta, _dataDir)
            { Owner = this };
            if (dlg.ShowDialog() != true) return;
            StatusText.Text = "تم حفظ إثبات التحويل (يُرفع عند الاتصال)";
            UpdateSyncBadge();
        }
    }
}
