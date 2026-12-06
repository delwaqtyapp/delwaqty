using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using Delwaqty.Pos.Core.Sales;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// A repayment collected at the counter (980). The amount was the whole dialog before;
    /// the method and, for a transfer, the reference are what make the payment verifiable
    /// once it reaches the server, so they are asked here rather than invented later.
    ///
    /// The reference rule is TransferRefRule - the same rule the sale path uses and the
    /// same one the server's _pos_transfer_ref applies - so a reference this dialog accepts
    /// is one the server will not bounce. The check happens BEFORE anything is queued.
    /// </summary>
    public partial class DebtPaymentDialog : Window
    {
        /// <summary>The amount collected; valid after the dialog returns true.</summary>
        public decimal Amount { get; private set; }
        /// <summary>cash, instapay or vodafone_cash; valid after the dialog returns true.</summary>
        public string Method { get; private set; }
        /// <summary>The trimmed transfer number, or null for cash. Valid after the dialog returns true.</summary>
        public string TransferRef { get; private set; }

        public DebtPaymentDialog(string customerName, decimal balance)
        {
            InitializeComponent();
            ThemeManager.InitForStartup();
            PromptText.Text = "المبلغ المحصل من " + customerName +
                              " (دينه الحالي " + balance.ToString("0.##", CultureInfo.InvariantCulture) + "):";
            // The common case at a counter is the whole debt, so offer it and let the
            // cashier type over it for a part payment.
            AmountBox.Text = balance.ToString("0.##", CultureInfo.InvariantCulture);
            AmountBox.SelectAll();
            AmountBox.Focus();
            Method = "cash";
        }

        private void Method_Changed(object sender, RoutedEventArgs e)
        {
            // Called during InitializeComponent for the default radio, before the fields
            // below exist.
            if (RefLabel == null || RefBox == null) return;
            var transfer = MethodInstaPay.IsChecked == true || MethodVodafone.IsChecked == true;
            RefLabel.Visibility = transfer ? Visibility.Visible : Visibility.Collapsed;
            RefBox.Visibility = transfer ? Visibility.Visible : Visibility.Collapsed;
            Hint.Visibility = Visibility.Collapsed;
            if (transfer) RefBox.Focus();
        }

        private string ChosenMethod()
        {
            if (MethodInstaPay.IsChecked == true) return "instapay";
            if (MethodVodafone.IsChecked == true) return "vodafone_cash";
            return "cash";
        }

        private void Save_Click(object sender, RoutedEventArgs e)
        {
            decimal amount;
            if (!decimal.TryParse((AmountBox.Text ?? "").Trim(), NumberStyles.Number,
                                  CultureInfo.InvariantCulture, out amount) || amount <= 0)
            {
                ShowHint("أدخل مبلغاً صحيحاً أكبر من صفر");
                return;
            }
            var method = ChosenMethod();
            // a transfer must carry its number, and it must be one the server accepts
            var problem = TransferRefRule.Validate(method, RefBox.Text, true);
            if (problem != null)
            {
                ShowHint(problem);
                return;
            }
            Amount = amount;
            Method = method;
            TransferRef = TransferRefRule.IsTransfer(method) ? TransferRefRule.Normalize(RefBox.Text) : null;
            DialogResult = true;
            Close();
        }

        private void ShowHint(string message)
        {
            Hint.Text = message;
            Hint.Visibility = Visibility.Visible;
        }
    }
}
