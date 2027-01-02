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
        // The rows on screen. Copy reads THIS snapshot, never the threshold box:
        // what the merchant sees is what the supplier gets, even if the box was
        // edited (or mistyped) after the last refresh.
        private System.Collections.Generic.List<LowStockReport.Row> _displayed;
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

        private void Reload()
        {
            decimal threshold;
            if (!LowStockReport.TryParseThreshold(_threshold.Text, out threshold))
            {
                // Refused, visibly: the list on screen stays as it was. A comma
                // ("2,5") or any unreadable text must never silently become a
                // different threshold (25, or a default 5) in the list or the order.
                _status.Text = "حد التنبيه مش مقروء أو أكبر من مليون: اكتبه بالأرقام وبنقطة عشرية (مثال: 2.5) — القائمة المعروضة زي ما هى.";
                return;
            }
            var rows = LowStockReport.Build(_products.All(), threshold);
            _displayed = rows;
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
            // The number the board used to leave out. Untracked products are excluded by design, and
            // a merchant reading a short list cannot tell a short list from a complete one - the
            // imported product with a blank stock cell is in his catalogue and absent here, silently.
            // The sentence only appears when there is something to say, and it names where to fix it.
            var untracked = LowStockReport.UntrackedCount(_products.All());
            _status.Text = (rows.Count == 0
                    ? "لا توجد نواقص: كل الأصناف المتتبعة فوق حد التنبيه."
                    : "عدد النواقص: " + rows.Count + ".")
                + (untracked == 0
                    ? ""
                    : " وفيه " + untracked + " صنف مش بيتتبع مخزونه، فمش ظاهر هنا — تقدر تظبطه من شاشة الأصناف.");
        }

        private void CopyOrder()
        {
            if (_displayed == null)
            {
                _status.Text = "اضغط تحديث الأول عشان القائمة تتعرض، وبعدين انسخ الطلب.";
                return;
            }
            var text = LowStockReport.ToSupplierText(
                _displayed, null, DateTime.Now.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture));
            Clipboard.SetText(text);
            _status.Text = "اتنسخ الطلب — الصقه للمورد في واتساب أو أى مكان.";
        }
    }
}
