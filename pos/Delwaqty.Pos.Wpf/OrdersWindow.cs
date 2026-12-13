using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using Delwaqty.Pos.Core.Orders;
using Delwaqty.Pos.Core.Sync;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Platform orders at the till (1375). The list is the server's, refreshed
    /// every 10 seconds; a new "order received" row beeps and banners. The
    /// till asks for transitions — start preparing, or scan the captain's
    /// pickup QR to start the delivery — and shows the server's answer
    /// before it shows a new state. Nothing here decides a status locally.
    /// </summary>
    public sealed class OrdersWindow : Window
    {
        private readonly SyncClient _sync;
        private readonly string _merchantId;
        private readonly Func<System.Threading.Tasks.Task<bool>> _ensureSession;
        private readonly DispatcherTimer _timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(10) };
        private readonly HashSet<string> _seenPending = new HashSet<string>();
        private bool _firstLoad = true;
        private bool _busy;

        private readonly DataGrid _grid = new DataGrid
        {
            AutoGenerateColumns = false,
            IsReadOnly = true,
            Height = 340,
            Margin = new Thickness(0, 8, 0, 8),
        };
        private readonly TextBlock _banner = new TextBlock
        {
            TextWrapping = TextWrapping.Wrap,
            FontWeight = FontWeights.Bold,
            Foreground = System.Windows.Media.Brushes.DarkGreen,
            Margin = new Thickness(0, 4, 0, 4),
        };
        private readonly TextBlock _status = new TextBlock { TextWrapping = TextWrapping.Wrap, Foreground = System.Windows.Media.Brushes.DarkSlateGray };
        private readonly Button _prepare = new Button { Content = "بدء التجهيز", Padding = new Thickness(14, 8, 14, 8), Margin = new Thickness(0, 0, 8, 0) };
        private readonly Button _scan = new Button { Content = "مسح QR الكابتن لبدء التوصيل", Padding = new Thickness(14, 8, 14, 8) };

        public sealed class Row
        {
            public CashierOrder Order;
            public string ShortId { get; set; }
            public string State { get; set; }
            public string Items { get; set; }
            public string Total { get; set; }
            public string Pay { get; set; }
            public string Captain { get; set; }
            public string When { get; set; }
        }

        public OrdersWindow(SyncClient sync, string merchantId, Func<System.Threading.Tasks.Task<bool>> ensureSession)
        {
            _sync = sync;
            _merchantId = merchantId;
            _ensureSession = ensureSession;
            Title = "أوردرات المنصة";
            FlowDirection = FlowDirection.RightToLeft;
            Width = 980;
            Height = 600;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;

            _grid.Columns.Add(new DataGridTextColumn { Header = "أوردر", Binding = new System.Windows.Data.Binding("ShortId"), Width = 90 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "الحالة", Binding = new System.Windows.Data.Binding("State"), Width = 110 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "الأصناف", Binding = new System.Windows.Data.Binding("Items"), Width = new DataGridLength(1, DataGridLengthUnitType.Star) });
            _grid.Columns.Add(new DataGridTextColumn { Header = "الإجمالي", Binding = new System.Windows.Data.Binding("Total"), Width = 80 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "الدفع", Binding = new System.Windows.Data.Binding("Pay"), Width = 90 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "الكابتن", Binding = new System.Windows.Data.Binding("Captain"), Width = 120 });
            _grid.Columns.Add(new DataGridTextColumn { Header = "الوقت", Binding = new System.Windows.Data.Binding("When"), Width = 120 });
            _grid.SelectionChanged += (s, e) => RefreshButtons();

            var actions = new StackPanel { Orientation = Orientation.Horizontal };
            _prepare.Click += async (s, e) => await StartPreparing();
            _scan.Click += async (s, e) => await ScanCaptainQr();
            actions.Children.Add(_prepare);
            actions.Children.Add(_scan);

            var panel = new StackPanel { Margin = new Thickness(14) };
            panel.Children.Add(_banner);
            panel.Children.Add(_grid);
            panel.Children.Add(actions);
            panel.Children.Add(_status);
            Content = panel;

            _timer.Tick += async (s, e) => await Reload();
            Loaded += async (s, e) => { await Reload(); _timer.Start(); };
            Closed += (s, e) => _timer.Stop();
            RefreshButtons();
        }

        private Row Selected { get { return _grid.SelectedItem as Row; } }

        private void RefreshButtons()
        {
            var row = Selected;
            _prepare.IsEnabled = !_busy && row != null && row.Order.CanStartPreparing;
            _scan.IsEnabled = !_busy && row != null && row.Order.CanStartDelivery;
        }

        private async System.Threading.Tasks.Task Reload()
        {
            if (_busy) return;
            try
            {
                if (!await _ensureSession()) { _status.Text = OrderStatusMessages.NoConnection; return; }
                var list = CashierOrdersList.Parse(await _sync.OrdersList(_merchantId));
                if (!list.Ok) { _status.Text = OrderStatusMessages.Arabic(list.Code); return; }

                var fresh = list.Orders.Where(o => o.Status == "pending" && !_seenPending.Contains(o.Id)).ToList();
                foreach (var o in list.Orders.Where(o => o.Status == "pending")) _seenPending.Add(o.Id);
                if (!_firstLoad && fresh.Count > 0)
                {
                    _banner.Text = "أوردر جديد وصل: " + fresh.Count + " أوردر مستني بدء التجهيز.";
                    try { System.Media.SystemSounds.Beep.Play(); } catch { }
                }
                else if (list.PendingCount == 0)
                {
                    _banner.Text = "";
                }
                _firstLoad = false;

                var selectedId = Selected?.Order?.Id;
                _grid.ItemsSource = list.Orders.Select(o => new Row
                {
                    Order = o,
                    ShortId = o.Id != null && o.Id.Length > 8 ? o.Id.Substring(0, 8) : o.Id,
                    State = OrderStatusMessages.StatusLabel(o.Status),
                    Items = o.ItemsSummary,
                    Total = MoneyText.Money(o.TotalAmount),
                    Pay = o.PaymentMethod == "cash" ? "كاش عند الاستلام" : (o.PaymentMethod ?? ""),
                    Captain = o.DriverName ?? (string.IsNullOrEmpty(o.DriverId) ? "لسه مفيش كابتن" : "كابتن معيّن"),
                    When = o.CreatedAt == null ? "" : DateTimeOffset.Parse(o.CreatedAt, CultureInfo.InvariantCulture).ToLocalTime().ToString("HH:mm", CultureInfo.InvariantCulture),
                }).ToList();
                if (selectedId != null)
                    foreach (var item in _grid.Items)
                        if ((item as Row)?.Order?.Id == selectedId) { _grid.SelectedItem = item; break; }
                if (string.IsNullOrEmpty(_status.Text) || _status.Text == OrderStatusMessages.NoConnection)
                    _status.Text = "آخر تحديث: " + DateTime.Now.ToString("HH:mm:ss", CultureInfo.InvariantCulture);
                RefreshButtons();
            }
            catch (RpcException ex) { _status.Text = "رفض الخادم الطلب: " + ex.StatusCode; }
            catch (Exception) { _status.Text = OrderStatusMessages.NoConnection; }
        }

        private async System.Threading.Tasks.Task StartPreparing()
        {
            var row = Selected;
            if (row == null || _busy) return;
            _busy = true; RefreshButtons();
            try
            {
                if (!await _ensureSession()) { _status.Text = OrderStatusMessages.NoConnection; return; }
                var res = OrderActionResult.Parse(await _sync.StartPreparing(_merchantId, row.Order.Id));
                _status.Text = res.Ok
                    ? (res.Already ? "الأوردر في التجهيز أصلاً." : "بدأ التجهيز. الحالة دلوقتي: جارى التجهيز.")
                    : OrderStatusMessages.Arabic(res.Code);
                await Reload();
            }
            catch (RpcException ex) { _status.Text = "رفض الخادم الطلب: " + ex.StatusCode + ". لم يُسجَّل شيء."; }
            catch (Exception) { _status.Text = OrderStatusMessages.NoConnection; }
            finally { _busy = false; RefreshButtons(); }
        }

        private async System.Threading.Tasks.Task ScanCaptainQr()
        {
            var row = Selected;
            if (row == null || _busy) return;
            var token = InputDialog.Ask(this, "مسح QR الكابتن",
                "امسح QR الاستلام اللي الكابتن عارضه على موبايله، أو اكتب الكود يدويًا:", "");
            if (string.IsNullOrWhiteSpace(token)) return;
            _busy = true; RefreshButtons();
            try
            {
                if (!await _ensureSession()) { _status.Text = OrderStatusMessages.NoConnection; return; }
                var res = OrderActionResult.Parse(await _sync.StartDelivery(_merchantId, row.Order.Id, token));
                _status.Text = res.Ok
                    ? "تم. الأوردر خرج للتوصيل مع الكابتن."
                    : OrderStatusMessages.Arabic(res.Code);
                await Reload();
            }
            catch (RpcException ex) { _status.Text = "رفض الخادم الطلب: " + ex.StatusCode + ". لم يُسجَّل شيء."; }
            catch (Exception) { _status.Text = OrderStatusMessages.NoConnection; }
            finally { _busy = false; RefreshButtons(); }
        }
    }
}
