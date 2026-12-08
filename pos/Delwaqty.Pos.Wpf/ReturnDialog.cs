using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using Delwaqty.Pos.Core.Returns;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Picks what comes back (856): a quantity per line, up to what is still returnable. It sends the
    /// quantities exactly as typed. The server prices the return, so nothing is worked out here.
    /// </summary>
    public sealed class ReturnDialog : Window
    {
        private readonly List<ReturnLine> _lines = new List<ReturnLine>();
        private readonly List<TextBox> _boxes = new List<TextBox>();
        private readonly TextBox _reason = new TextBox { Padding = new Thickness(6), Margin = new Thickness(0, 4, 0, 10) };

        /// <summary>The lines the cashier picked, sent as [{"line_index":0,"qty":1}] via ReturnLines.</summary>
        public readonly List<ReturnPick> Picks = new List<ReturnPick>();
        public string Reason;

        public ReturnDialog(ReturnableSale sale)
        {
            Title = "مرتجع أصناف";
            FlowDirection = FlowDirection.RightToLeft;
            Width = 540;
            SizeToContent = SizeToContent.Height;
            MaxHeight = 640;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;
            ResizeMode = ResizeMode.NoResize;

            var panel = new StackPanel { Margin = new Thickness(16) };
            panel.Children.Add(new TextBlock
            {
                Text = "اكتب الكمية المرتجعة لكل صنف، واترك الباقي فارغاً. المبلغ بيحسبه الخادم.",
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 0, 0, 10),
            });

            var scroll = new ScrollViewer { MaxHeight = 360, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
            var rows = new StackPanel();
            foreach (var l in sale.Lines)
            {
                if (l.RefundableQty <= 0m) continue;
                var row = new Grid { Margin = new Thickness(0, 3, 0, 3) };
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(110) });
                var label = new TextBlock
                {
                    Text = (l.Name ?? "صنف") + "  (المتبقي للإرجاع: " +
                           l.RefundableQty.ToString("0.###", System.Globalization.CultureInfo.InvariantCulture) + ")",
                    TextWrapping = TextWrapping.Wrap,
                    VerticalAlignment = VerticalAlignment.Center,
                };
                var box = new TextBox { Padding = new Thickness(6), Margin = new Thickness(8, 0, 0, 0) };
                Grid.SetColumn(label, 0);
                Grid.SetColumn(box, 1);
                row.Children.Add(label);
                row.Children.Add(box);
                rows.Children.Add(row);
                _lines.Add(l);
                _boxes.Add(box);
            }
            if (_lines.Count == 0)
                rows.Children.Add(new TextBlock { Text = "لا يوجد ما يُرجَع في هذه الفاتورة.", Foreground = System.Windows.Media.Brushes.Firebrick });
            scroll.Content = rows;
            panel.Children.Add(scroll);

            panel.Children.Add(new TextBlock { Text = "سبب المرتجع (اختياري):", Margin = new Thickness(0, 10, 0, 0) });
            panel.Children.Add(_reason);

            var buttons = new StackPanel { Orientation = Orientation.Horizontal };
            var ok = new Button { Content = "تنفيذ المرتجع", Padding = new Thickness(16, 8, 16, 8), IsEnabled = _lines.Count > 0 };
            var cancel = new Button { Content = "إلغاء", Padding = new Thickness(16, 8, 16, 8), Margin = new Thickness(8, 0, 0, 0), IsCancel = true };
            ok.Click += (s, e) => Confirm();
            buttons.Children.Add(ok);
            buttons.Children.Add(cancel);
            panel.Children.Add(buttons);
            Content = panel;
        }

        private void Confirm()
        {
            Picks.Clear();
            for (var i = 0; i < _lines.Count; i++)
            {
                var text = _boxes[i].Text;
                if (string.IsNullOrWhiteSpace(text)) continue;
                string qty, problem;
                if (!ReturnMessages.TryParseQty(text, out qty, out problem))
                {
                    // The parser's own line when it has one - "1,234" reads two ways - then the
                    // line it is about, because a return can carry several lines and the figure
                    // alone does not say which one he is fixing.
                    MessageBox.Show(this,
                        (problem != null ? problem + "\n" + _lines[i].Name : "الكمية غير صحيحة للصنف: " + _lines[i].Name),
                        "مرتجع", MessageBoxButton.OK, MessageBoxImage.Warning);
                    return;
                }
                Picks.Add(new ReturnPick
                {
                    LineIndex = _lines[i].LineIndex,
                    Name = _lines[i].Name,
                    RefundableQty = _lines[i].RefundableQty,
                    Qty = qty,
                });
            }
            if (Picks.Count == 0)
            {
                MessageBox.Show(this, ReturnMessages.Arabic("NOTHING_TO_RETURN"), "مرتجع",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            Reason = string.IsNullOrWhiteSpace(_reason.Text) ? null : _reason.Text.Trim();
            DialogResult = true;
        }
    }
}
