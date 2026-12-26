using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using Delwaqty.Pos.Core.Catalog;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// "أصناف مش بنتبع مخزونها": the products the reorder board cannot list because nobody
    /// counted them. Read-only on purpose - the count is set in the catalogue screen, where the
    /// product already has an edit path and a place to say what the new count is. This window
    /// exists so the board's line leads somewhere instead of naming a number the merchant then
    /// has to hunt for.
    ///
    /// The wording is the merchant's, not the schema's: untracked is a choice he made (or a
    /// blank cell he left), not a fault, and a shop that reads it as an error goes looking for
    /// what it broke.
    /// </summary>
    public sealed class UntrackedStockWindow : Window
    {
        private sealed class Row
        {
            public string Name { get; set; }
            public string Barcode { get; set; }
        }

        public UntrackedStockWindow(IEnumerable<RetailProduct> products)
        {
            Title = "أصناف مش بنتبع مخزونها";
            FlowDirection = FlowDirection.RightToLeft;
            Width = 640;
            Height = 520;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;

            var grid = new DataGrid
            {
                AutoGenerateColumns = false,
                IsReadOnly = true,
                Height = 330,
                Margin = new Thickness(0, 8, 0, 8),
            };
            grid.Columns.Add(new DataGridTextColumn
            {
                Header = "الصنف",
                Binding = new System.Windows.Data.Binding("Name"),
                Width = new DataGridLength(1, DataGridLengthUnitType.Star),
            });
            grid.Columns.Add(new DataGridTextColumn
            {
                Header = "الباركود",
                Binding = new System.Windows.Data.Binding("Barcode"),
                Width = 160,
            });

            var rows = new List<Row>();
            if (products != null)
            {
                foreach (var p in products)
                {
                    if (p == null) continue;
                    rows.Add(new Row
                    {
                        Name = LowStockReport.DisplayName(p),
                        Barcode = string.IsNullOrWhiteSpace(p.Barcode) ? "-" : p.Barcode.Trim(),
                    });
                }
            }
            grid.ItemsSource = rows;

            var note = new TextBlock
            {
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 4, 0, 0),
                Text = "الأصناف دي في الكتالوج وبتتبيع عادي، بس مش بنحسب لها مخزون، عشان كده مش بتظهر في "
                     + "قائمة النواقص. ده اختيار مش خطأ، وتقدر ترجع فيه في أي وقت: افتح الصنف من شاشة "
                     + "الأصناف واكتب رصيده. أي رقم تكتبه، حتى صفر، معناه إن الصنف بقى متتبع وهتلاقيه هنا "
                     + "وفي قائمة النواقص.",
            };

            var close = new Button
            {
                Content = "تمام",
                Padding = new Thickness(14, 8, 14, 8),
                HorizontalAlignment = HorizontalAlignment.Left,
                Margin = new Thickness(0, 8, 0, 0),
            };
            close.Click += (s, e) => Close();

            var panel = new StackPanel { Margin = new Thickness(14) };
            panel.Children.Add(new TextBlock
            {
                Text = rows.Count == 1 ? "صنف واحد" : rows.Count + " صنف",
                FontSize = 16,
                FontWeight = FontWeights.Bold,
            });
            panel.Children.Add(grid);
            panel.Children.Add(note);
            panel.Children.Add(close);
            Content = panel;
        }
    }
}
