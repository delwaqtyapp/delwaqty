using System;
using System.Collections;
using System.Windows;
using System.Windows.Controls;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Customers and debts tab body (approved mockup, Dec 3 2026), as its own
    /// control so one owner per file. The window owns the list, the server calls
    /// and the debt rules; the control draws and raises.
    ///
    /// Wiring for team 1, in MainWindow.xaml:
    ///     <local:CustomersTab x:Name="CustomersTab" Grid.Row="..." />
    /// and where the tab used to be wired:
    ///     CustomersTab.SetRows(rows);          // same row type as before (Name, Phone, Balance)
    ///     CustomersTab.SaveCustomerRequested += (s, name) => SaveCustomer(name);
    ///     CustomersTab.DebtPaymentRequested += (s, e) => DebtPayment();
    /// The phone comes from the control's second box, read through PhoneText.
    /// </summary>
    public partial class CustomersTab : UserControl
    {
        /// <summary>Save was pressed; the name is in the argument, the phone in PhoneText.</summary>
        public event EventHandler<string> SaveCustomerRequested;

        /// <summary>A payment against the selected customer.</summary>
        public event EventHandler DebtPaymentRequested;

        public CustomersTab()
        {
            InitializeComponent();
        }

        public void SetRows(IEnumerable rows)
        {
            CustomersGrid.ItemsSource = rows;
        }

        public object SelectedRow { get { return CustomersGrid.SelectedItem; } }

        public string NameText { get { return (CustomerNameBox.Text ?? "").Trim(); } }

        public string PhoneText { get { return (CustomerPhoneBox.Text ?? "").Trim(); } }

        public void ClearNewCustomer()
        {
            CustomerNameBox.Text = "";
            CustomerPhoneBox.Text = "";
        }

        private void SaveCustomer_Click(object sender, RoutedEventArgs e)
        {
            var handler = SaveCustomerRequested;
            if (handler != null) handler(this, NameText);
        }

        private void DebtPayment_Click(object sender, RoutedEventArgs e)
        {
            var handler = DebtPaymentRequested;
            if (handler != null) handler(this, EventArgs.Empty);
        }
    }
}
