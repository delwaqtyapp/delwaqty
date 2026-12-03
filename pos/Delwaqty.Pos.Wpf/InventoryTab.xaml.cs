using System;
using System.Collections;
using System.Windows;
using System.Windows.Controls;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// The inventory tab body (approved mockup, Dec 3 2026), as its own control so
    /// one owner per file: MainWindow keeps the data, the shop scope and every
    /// decision; this control draws the list and raises what the cashier asked for.
    ///
    /// Wiring for team 1, in MainWindow.xaml:
    ///     <local:InventoryTab x:Name="InventoryTab" Grid.Row="..." />
    /// and in the window's constructor (or where the tab used to be wired):
    ///     InventoryTab.SearchChanged += (s, text) => StockSearch_TextChanged(text);
    ///     InventoryTab.CountSubmitted += (s, counted) => RecordCount_Click(counted);
    ///     InventoryTab.AddProductRequested += (s, e) => AddProduct_Click();
    ///     InventoryTab.PriceChangeRequested += (s, e) => PriceChange_Click();
    ///     InventoryTab.BulkPriceRequested += (s, e) => BulkPrice_Click();
    /// and wherever the results are set today:
    ///     InventoryTab.SetRows(rows);   // the same row type the old grid bound to
    /// The old handlers keep their names; only their arguments change, because the
    /// control owns the text boxes.
    /// </summary>
    public partial class InventoryTab : UserControl
    {
        /// <summary>The cashier typed in the search box.</summary>
        public event EventHandler<string> SearchChanged;

        /// <summary>Count submitted; null when the box does not hold a number.</summary>
        public event EventHandler<decimal?> CountSubmitted;

        public event EventHandler AddProductRequested;
        public event EventHandler PriceChangeRequested;
        public event EventHandler BulkPriceRequested;

        public InventoryTab()
        {
            InitializeComponent();
        }

        /// <summary>The same rows the old StockResults grid bound to (DisplayName, DisplayPrice, DisplayStock).</summary>
        public void SetRows(IEnumerable rows)
        {
            StockResults.ItemsSource = rows;
        }

        /// <summary>The row the cashier picked, if any; the count applies to it.</summary>
        public object SelectedRow { get { return StockResults.SelectedItem; } }

        public void ClearCounted()
        {
            CountedBox.Text = "";
        }

        private void StockSearch_TextChanged(object sender, TextChangedEventArgs e)
        {
            var handler = SearchChanged;
            if (handler != null) handler(this, StockSearchBox.Text);
        }

        private void RecordCount_Click(object sender, RoutedEventArgs e)
        {
            var handler = CountSubmitted;
            if (handler == null) return;
            decimal counted;
            if (!decimal.TryParse((CountedBox.Text ?? "").Trim(), out counted) || counted < 0)
            {
                handler(this, null);
                return;
            }
            handler(this, counted);
        }

        private void AddProduct_Click(object sender, RoutedEventArgs e)
        {
            var handler = AddProductRequested;
            if (handler != null) handler(this, EventArgs.Empty);
        }

        private void PriceChange_Click(object sender, RoutedEventArgs e)
        {
            var handler = PriceChangeRequested;
            if (handler != null) handler(this, EventArgs.Empty);
        }

        private void BulkPrice_Click(object sender, RoutedEventArgs e)
        {
            var handler = BulkPriceRequested;
            if (handler != null) handler(this, EventArgs.Empty);
        }
    }
}
