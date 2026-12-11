using System;
using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using Delwaqty.Pos.Core.Catalog;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// "قائمة النواقص": tracked products at or below the alert threshold, read from the local
    /// catalogue only (offline, read-only). The copy button puts a supplier-ready Arabic order
    /// on the clipboard; sending it stays the merchant's own hand.
    /// </summary>
    public sealed class LowStockWindow : Window
    {
        private readonly RetailCatalogCache _products;
        private readonly TextBox _threshold = new TextBox { Text = "5", Width = 70, FontSize = 16, Margin = new Thickness(8, 0, 8, 0) };
        private readonly DataGrid _grid = new DataGrid
        {
            AutoGenerateColumns = false,
            IsReadOnly = true,
            Height = 360,
            Margin = new Thickness(0, 8, 0, 8),
        };
        private readonly TextBlock _status = new TextBlock { TextWrapping = TextWrapping.Wrap, Foreground = System.Windows.Media.Brushes.DarkSlateGray };

        public sealed class Row
        {
            public string Name { get; set; }
            public string Stock { get; set; }
            public string State { get; set; }
            public string Suggested { get; set; }
        }

        public LowStockWindow(RetailCatalogCache products)
        {
            _products = products;
            Title = "قائمة النواقص";
            FlowDirection = FlowDirection.RightToLeft;
            Width = 760;
            Height = 560;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;

            _grid.Columns.Add(new DataGridTextColumn { Header = "الصنف", Binding = new System.Windows.Data.Binding("Name"), Width = new DataGridLength(1, DataGridLengthUnitType.Star) });
            _grid.Columns.Add(new DataGridTextColumn { Header = "المتبقي", Binding = new System.Windows.Data.Binding("Stock"), Width = 90 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "الحالة", Binding = new System.Windows.Data.Binding("State"), Width = 90 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "المقترح للطلب", Binding = new System.Windows.Data.Binding("Suggested"), Width = 120 });

            var top = new StackPanel { Orientation = Orientation.Horizontal };
            top.Children.Add(new TextBlock { Text = "حد التنبيه (المتبقي أو أقل):", VerticalAlignment = VerticalAlignment.Center });
            top.Children.Add(_threshold);
            var refresh = new Button { Content = "تحديث", Padding = new Thickness(14, 8, 14, 8) };
            refresh.Click += (s, e) => Reload();
            top.Children.Add(refresh);

            var copy = new Button
            {
                Content = "نسخ طلب للمورد",
                Padding = new Thickness(14, 8, 14, 8),
                HorizontalAlignment = HorizontalAlignment.Left,
            };
            copy.Click += (s, e) => CopyOrder();

            var panel = new StackPanel { Margin = new Thickness(14) };
            panel.Children.Add(top);
            panel.Children.Add(_grid);
            panel.Children.Add(copy);
            panel.Children.Add(_status);
            Content = panel;
            Loaded += (s, e) => Reload();
        }

        private decimal Threshold()
        {
            decimal v;
            return decimal.TryParse(_threshold.Text, NumberStyles.Number, CultureInfo.InvariantCulture, out v) && v >= 0
                ? v
                : 5m;
        }

        private System.Collections.Generic.List<LowStockReport.Row> Current()
        {
            return LowStockReport.Build(_products.All(), Threshold());
        }

        private void Reload()
        {
            var rows = Current();
            var view = new System.Collections.Generic.List<Row>();
            foreach (var r in rows)
            {
                view.Add(new Row
                {
                    Name = LowStockReport.DisplayName(r.Product),
                    Stock = LowStockReport.Qty(r.Stock),
                    State = r.IsOut ? "نافد" : "قرب يخلص",
                    Suggested = LowStockReport.Qty(r.SuggestedQty),
                });
            }
            _grid.ItemsSource = view;
            _status.Text = rows.Count == 0
                ? "لا توجد نواقص: كل الأصناف المتتبعة فوق حد التنبيه."
                : "عدد النواقص: " + rows.Count + " — الأصناف بلا عدّ مخزون لا تظهر هنا.";
        }

        private void CopyOrder()
        {
            var text = LowStockReport.ToSupplierText(
                Current(), null, DateTime.Now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture));
            Clipboard.SetText(text);
            _status.Text = "اتنسخ الطلب — الصقه للمورد في واتساب أو أى مكان.";
        }
    }
}
