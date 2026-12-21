using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using Delwaqty.Pos.Core.Close;
using Delwaqty.Pos.Core.Returns;
using Delwaqty.Pos.Core.Sync;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// The owner's returns list (856), newest first, read from the server. A return that took cash
    /// out of a shift that is still open can be undone here; the row says so. A return whose
    /// platform commission was already settled carries a plain-Arabic note saying nothing is owed.
    /// </summary>
    public sealed class ReturnsWindow : Window
    {
        private readonly SyncClient _sync;
        private readonly string _merchantId;
        private readonly Func<System.Threading.Tasks.Task<bool>> _ensureSession;
        private readonly CashMovementsLog _cashMovements;
        private readonly Func<string> _currentShiftId;
        private readonly Action _onCashMoved;
        private readonly DataGrid _grid = new DataGrid
        {
            AutoGenerateColumns = false,
            IsReadOnly = true,
            Height = 320,
            Margin = new Thickness(0, 8, 0, 8),
        };
        private readonly TextBlock _note = new TextBlock { TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 4, 0, 4) };
        private readonly TextBlock _status = new TextBlock { TextWrapping = TextWrapping.Wrap, Foreground = System.Windows.Media.Brushes.DarkSlateGray };

        public sealed class Row
        {
            public string ReturnId;
            public bool Undoable;
            public string Number { get; set; }
            public string Kind { get; set; }
            public string Total { get; set; }
            public string Cash { get; set; }
            public string Debt { get; set; }
            public string Other { get; set; }
            public string When { get; set; }
            public string Flag { get; set; }
        }

        public ReturnsWindow(SyncClient sync, string merchantId, Func<System.Threading.Tasks.Task<bool>> ensureSession,
            CashMovementsLog cashMovements = null, Func<string> currentShiftId = null, Action onCashMoved = null)
        {
            _sync = sync;
            _merchantId = merchantId;
            _ensureSession = ensureSession;
            _cashMovements = cashMovements;
            _currentShiftId = currentShiftId;
            _onCashMoved = onCashMoved;
            Title = "سجل المرتجعات";
            FlowDirection = FlowDirection.RightToLeft;
            Width = 900;
            Height = 560;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;

            _grid.Columns.Add(new DataGridTextColumn { Header = "رقم", Binding = new System.Windows.Data.Binding("Number"), Width = 60 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "النوع", Binding = new System.Windows.Data.Binding("Kind"), Width = 90 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "الإجمالي", Binding = new System.Windows.Data.Binding("Total"), Width = 80 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "نقداً من الدرج", Binding = new System.Windows.Data.Binding("Cash"), Width = 100 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "من المديونية", Binding = new System.Windows.Data.Binding("Debt"), Width = 90 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "خارج الدرج", Binding = new System.Windows.Data.Binding("Other"), Width = 90 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "الوقت", Binding = new System.Windows.Data.Binding("When"), Width = 130 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "ملاحظة", Binding = new System.Windows.Data.Binding("Flag"), Width = new DataGridLength(1, DataGridLengthUnitType.Star) });

            var panel = new StackPanel { Margin = new Thickness(14) };
            panel.Children.Add(_note);
            panel.Children.Add(_grid);
            var undo = new Button
            {
                Content = "إلغاء المرتجع المحدد (ينفع طالما الوردية مفتوحة)",
                Padding = new Thickness(14, 8, 14, 8),
                HorizontalAlignment = HorizontalAlignment.Left,
            };
            undo.Click += async (s, e) => await UndoSelected();
            panel.Children.Add(undo);
            panel.Children.Add(_status);
            Content = panel;
            Loaded += async (s, e) => await Reload();
        }

        private static string Fmt(decimal v)
        {
            return MoneyText.Money(v);
        }

        private async System.Threading.Tasks.Task Reload()
        {
            try
            {
                if (!await _ensureSession()) { _status.Text = ReturnMessages.NoConnection; return; }
                var list = ReturnsList.Parse(await _sync.ReturnsList(_merchantId));
                if (!list.Ok) { _status.Text = "تعذر تحميل السجل."; return; }
                _note.Text = "نقدية خرجت من درج الوردية المفتوحة بسبب المرتجعات: " + Fmt(list.OpenShiftCashReturned) +
                             " (تُخصم من المتوقع عند التقفيل)";
                _grid.ItemsSource = list.Rows.Select(r => new Row
                {
                    ReturnId = r.ReturnId,
                    Undoable = r.Undoable,
                    Number = r.Number.ToString(CultureInfo.InvariantCulture),
                    Kind = r.Kind == "return_undo" ? "إلغاء مرتجع" : "مرتجع",
                    Total = Fmt(r.TotalRefund),
                    Cash = Fmt(r.RefundCash),
                    Debt = Fmt(r.RefundDebt),
                    Other = Fmt(r.RefundOther),
                    When = r.CreatedAt == null ? "" : DateTimeOffset.Parse(r.CreatedAt, CultureInfo.InvariantCulture).ToLocalTime().ToString("yyyy/MM/dd HH:mm", CultureInfo.InvariantCulture),
                    Flag = string.Join(" ", r.FlagMessages),
                }).ToList();
                _status.Text = "";
            }
            catch (RpcException ex) { _status.Text = "رفض الخادم الطلب: " + ex.StatusCode; }
            catch (Exception) { _status.Text = ReturnMessages.NoConnection; }
        }

        private async System.Threading.Tasks.Task UndoSelected()
        {
            var row = _grid.SelectedItem as Row;
            if (row == null) { _status.Text = "اختر مرتجعاً من القائمة."; return; }
            if (!row.Undoable) { _status.Text = ReturnMessages.Arabic("UNDO_SHIFT_CLOSED"); return; }
            if (MessageBox.Show(this, "إلغاء المرتجع رقم " + row.Number + "؟ النقدية اللي خرجت من الدرج بترجع، والأصناف بتخرج من المخزون تاني.",
                    "إلغاء مرتجع", MessageBoxButton.YesNo, MessageBoxImage.Question) != MessageBoxResult.Yes) return;
            try
            {
                if (!await _ensureSession()) { _status.Text = ReturnMessages.NoConnection; return; }
                var res = ReturnResult.Parse(await _sync.ReturnUndo(_merchantId, row.ReturnId, Guid.NewGuid().ToString()));
                if (res.Ok && _cashMovements != null)
                {
                    // The undo puts the cash back: its refund_cash is the negative
                    // row, journaled against the open shift so expected cash nets.
                    _cashMovements.Record(res.ReturnId, _currentShiftId?.Invoke(),
                        CashMovementsLog.ReturnCash, res.RefundCash);
                    _onCashMoved?.Invoke();
                }
                _status.Text = res.Ok ? "تم إلغاء المرتجع. رجعت للدرج: " + Fmt(-res.RefundCash)
                                      : ReturnMessages.Arabic(res.Code, res.RefundableQty);
                await Reload();
            }
            catch (RpcException ex) { _status.Text = "رفض الخادم الطلب: " + ex.StatusCode + ". لم يُسجَّل شيء."; }
            catch (Exception) { _status.Text = ReturnMessages.NoConnection; }
        }
    }
}
