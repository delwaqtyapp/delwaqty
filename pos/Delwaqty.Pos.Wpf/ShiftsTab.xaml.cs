using System;
using System.Collections;
using System.Windows;
using System.Windows.Controls;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Shifts tab body (approved mockup, Dec 3 2026), as its own control so one
    /// owner per file. The window owns the shift, the cash maths and the void; the
    /// control draws the drawer, the expected cash and the sales, and raises what
    /// the cashier asked for.
    ///
    /// Wiring for team 1, in MainWindow.xaml:
    ///     <local:ShiftsTab x:Name="ShiftsTab" Grid.Row="..." />
    /// and where the tab used to be wired:
    ///     ShiftsTab.SetState("الوردية مفتوحة من 9:10 ص · سمير جرجس");
    ///     ShiftsTab.SetExpectedCash("3390.00 ج.م");
    ///     ShiftsTab.SetRows(rows);                    // same row type as before
    ///     ShiftsTab.OpenShiftRequested += (s, floatCash) => OpenShift(floatCash);
    ///     ShiftsTab.CloseShiftRequested += (s, closingCash) => CloseShift(closingCash);
    ///     ShiftsTab.VoidSaleRequested += (s, e) => VoidSelectedSale();
    /// A box that does not hold a number raises null, so the window can say so in
    /// its own words instead of the control guessing.
    /// </summary>
    public partial class ShiftsTab : UserControl
    {
        public event EventHandler<decimal?> OpenShiftRequested;
        public event EventHandler<decimal?> CloseShiftRequested;
        public event EventHandler VoidSaleRequested;

        public ShiftsTab()
        {
            InitializeComponent();
        }

        public void SetState(string text)
        {
            ShiftStateText.Text = string.IsNullOrWhiteSpace(text) ? "—" : text.Trim();
        }

        public void SetExpectedCash(string text)
        {
            ExpectedCashText.Text = string.IsNullOrWhiteSpace(text) ? "—" : text.Trim();
        }

        public void SetRows(IEnumerable rows)
        {
            ShiftSalesGrid.ItemsSource = rows;
        }

        public object SelectedRow { get { return ShiftSalesGrid.SelectedItem; } }

        public void SetCloseResult(string text)
        {
            CloseResultText.Text = string.IsNullOrWhiteSpace(text) ? "" : text.Trim();
        }

        private void OpenShift_Click(object sender, RoutedEventArgs e)
        {
            var handler = OpenShiftRequested;
            if (handler != null) handler(this, Parse(FloatBox.Text));
        }

        private void CloseShift_Click(object sender, RoutedEventArgs e)
        {
            var handler = CloseShiftRequested;
            if (handler != null) handler(this, Parse(ClosingCashBox.Text));
        }

        private void VoidSale_Click(object sender, RoutedEventArgs e)
        {
            var handler = VoidSaleRequested;
            if (handler != null) handler(this, EventArgs.Empty);
        }

        private static decimal? Parse(string text)
        {
            decimal value;
            if (!decimal.TryParse((text ?? "").Trim(), out value) || value < 0) return null;
            return value;
        }
    }
}
