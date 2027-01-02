using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;
using Delwaqty.Pos.Core.Accounts;
using Delwaqty.Pos.Core.Auth;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Close;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Delwaqty.Pos.Core.Time;
using System.Windows.Media;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Cashier main window. All business rules live in Delwaqty.Pos.Core;
    /// this code-behind is wiring. Offline-first: every operation is enqueued
    /// to the local outbox and synced when connectivity returns.
    /// NOTE: compile-verified on Linux; UI run-testing requires Windows
    /// (pos/docs/windows-run-test-checklist.md).
    /// </summary>
    public partial class MainWindow : Window
    {
        /// <summary>One search hit, wrapping a store product.</summary>
        public sealed class SearchRow
        {
            public string ProductId;        // store product id
            public string DisplayName { get; set; }
            public string DisplayPrice { get; set; }
            public string DisplayStock { get; set; }
            public string Barcode { get; set; }
            public decimal Price;
            /// <summary>1355: this row counts as medicine — the server flag,
            /// a name in either language that declares medicine (brand names
            /// included), or a medicine category. The sale line carries it
            /// as its declaration, so the category-only item the name gate
            /// cannot see, and the brand-named item whose Arabic display
            /// name is generic, are both refused at the till too.</summary>
            public bool IsMedicine;
            /// <summary>The product's selling unit, carried so the sale line and the slip can name it.</summary>
            public string Unit;
        }

        private readonly ActivationService _activation;
        private readonly ActivationState _state;
        /// <summary>Set by the account-first startup: used to keep the clock
        /// and the subscription fresh while running local-only.</summary>
        internal AccountContext Accounts;
        private readonly HashSet<string> _loggedFailures = new HashSet<string>();
        private readonly string _dataDir;   // the merchant+flavor scope dir (#116)
        private Delwaqty.Pos.Core.Drawer.DrawerSettings _drawer;   // cash drawer, off unless the shop asks

        private readonly HttpClientFactory _http = new HttpClientFactory();
        private readonly Delwaqty.Pos.Core.Ota.OtaUpdateService _ota;
        private readonly SyncClient _sync;
        private readonly AuthClient _auth;
        private AuthSession _session;

        private readonly RetailCatalogCache _products;   // store products
        private readonly PosLocalDb _localDb;            // outbox + journal, one db (#120)
        private readonly SyncEngine _engine;
        private readonly LicenseRefresher _licenseRefresher;
        private PosMode _mode = PosMode.Full;
        /// <summary>One explanation of a locked licence per run, not one per sale attempt (#1383).</summary>
        private bool _licencePromptShown;
        /// <summary>Re-entrancy guard for the async pay path (#1380).</summary>
        private bool _payBusy;
        /// <summary>What the status strip is currently saying, so its button knows what it does.</summary>
        private StripKind _stripKind = StripKind.None;

        private readonly SaleBuilder _sale = new SaleBuilder();
        private readonly ObservableCollection<SaleLine> _cart = new ObservableCollection<SaleLine>();
        private List<PullApplier.PosCustomer> _customers = new List<PullApplier.PosCustomer>();
        private string _currentShiftId;   // local grouping id (op id until adopted)
        private string _serverShiftId;    // real pos_shifts id once the shift_open synced
        private decimal _currentFloat;
        private readonly DispatcherTimer _syncTimer;
        /// <summary>857: pulls changes every 15 seconds. Separate from _syncTimer so the
        /// push and the license refresh keep their 60-second cadence.</summary>
        private readonly DispatcherTimer _pullTimer;
        /// <summary>861: the ledger is read from the start once per launch. Ledger ids come
        /// from a sequence, so a transaction that took a lower id and committed after a
        /// pull had already passed it would otherwise be invisible to this till for ever.</summary>
        private bool _ledgerFromStart = true;
        /// <summary>One full product pull per launch, the same medicine the ledger takes.
        /// A product write stamps updated_at with its transaction start, so a writer that
        /// started before a pull and committed after it carries a stamp older than the
        /// cursor that pull saved, and an incremental pull would never send it. A full
        /// pull at launch repairs that, and every restart repairs it again. Absence from
        /// a full list is a real deletion, so that one pull may also remove what is gone.</summary>
        private bool _productsFromStart = true;
        /// <summary>One gate for the pull itself, whichever path started it. The poll and
        /// the sync tick each guard their own loop, which still let both call the pull at
        /// the same time: the older response could then land last and save an older
        /// cursor over a newer one. Push and license work stay outside this gate.</summary>
        private readonly System.Threading.SemaphoreSlim _pullGate =
            new System.Threading.SemaphoreSlim(1, 1);
        /// <summary>Guards the poll only. It must not share the sync tick's flag, or a pull
        /// that runs long makes the tick skip itself and take uploads and the clock with it.</summary>
        private bool _pulling;

        // Who is at the till. Null until the app hands over the switch (it does, at
        // startup), and the owner whenever nobody signed in as staff.
        private StaffSwitch _staffSwitch;

        private readonly DispatcherTimer _clockTimer;
        private bool _syncing;

        public MainWindow(ActivationService activation, ActivationState state)
        {
            InitializeComponent();

            _activation = activation;
            _dataDir = activation.CurrentScopeDir;
            _state = state;
            _drawer = Delwaqty.Pos.Core.Drawer.DrawerSettings.Load(_dataDir);

            _sync = new SyncClient(PosConfig.SupabaseUrl, PosConfig.SupabaseAnonKey, _http.Client);
            _ota = new Delwaqty.Pos.Core.Ota.OtaUpdateService(_http.Client);
            _auth = new AuthClient(PosConfig.SupabaseUrl, PosConfig.SupabaseAnonKey, _http.Client);
            _products = new RetailCatalogCache(Path.Combine(_dataDir, "products.db"));
            _localDb = new PosLocalDb(Path.Combine(_dataDir, "pos.db"));
            // 1355: the medicine gate asks the stored license verdict at
            // AddLine and at Close; no verdict, or one too old, refuses.
            _sale.PharmacyLicensedProvider = PharmacyLicensedNow;
            // 698: unacknowledged commission alerts survive a restart — the
            // server never re-reports a pushed sale (631), so the local
            // record is the only copy until the cashier acknowledges it.
            foreach (var e in _localDb.CommissionMissing.All())
                _commissionMissingSales.Add(new KeyValuePair<string, string>(e.SaleId, e.OpId));
            _engine = new SyncEngine(_localDb.Outbox, _sync, state.MerchantId);
            _licenseRefresher = new LicenseRefresher(activation, _sync);
            _mode = LicenseGuard.Evaluate(state, DateTimeOffset.UtcNow);

            ConfigureFlavor();
            ThemeManager.Attach(this, activation.RootDir);
            CartGrid.ItemsSource = _cart;
            LoadShiftState();
            RefreshShiftSales();
            UpdateSyncBadge();
            UpdateLicenseBadge();
            DeviceText.Text = "الجهاز: " + state.DeviceId + "  |  الإصدار " + PosConfig.AppVersion +
                "  |  نسخة " + PosConfig.BuildFlavor;
            LoadDrawerSettingsIntoUi();

#if !SCREENSHOT_TOUR
            // Tour build: no periodic sync - SyncNow is the only path that
            // touches the license refresher / sync engine / Supabase, and the
            // tour must never talk to production (security review).
            _syncTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(PosConfig.SyncIntervalSeconds) };
            _syncTimer.Tick += async (s, e) => await SyncNow();
            _syncTimer.Start();
            _pullTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(PosConfig.PullIntervalSeconds) };
            _pullTimer.Tick += async (s, e) => await PullTickAsync();
            _pullTimer.Start();
#endif
            _clockTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(30) };
            _clockTimer.Tick += (s, e) => ClockText.Text = DateTime.Now.ToString("yyyy/MM/dd HH:mm");
            _clockTimer.Start();
#if SCREENSHOT_TOUR
            // CI screenshot tour: start the marker-synchronized capture walk on
            // Loaded, once every field, control and dataset is initialized -
            // and NEVER SyncNow, so the tour cannot lock on the synthetic key
            // or reach production (security review).
            Loaded += OnScreenshotTourLoaded;
#else
            Loaded += async (s, e) => await SyncNow();
            Loaded += async (s, e) => await OfferUpdateIfAvailable();
#endif
            Closed += (s, e) => { _syncTimer?.Stop(); _pullTimer?.Stop(); _clockTimer.Stop(); _localDb.Dispose(); };
            ApplyMode();
        }

        // ==================== LICENSE MODE (#119) ====================

        private void ApplyMode()
        {
            if (_mode == PosMode.Locked)
            {
                StatusText.Text = "الترخيص موقوف أو منتهي — البيع متوقف. بياناتك محفوظة وتُرفع عند التجديد.";
            }
            else if (_mode == PosMode.Grace)
            {
                StatusText.Text = "الترخيص منتهي — فترة سماح. جدد الاشتراك قريباً.";
            }
            // #1385: the "already explained" flag lasts only as long as the lock,
            // so a later lapse gets the full explanation and the manual route to
            // the subscription screen again.
            if (_mode != PosMode.Locked) _licencePromptShown = false;
            UpdateLicenseBadge();
            RefreshStatusStrip();
        }

        /// <summary>
        /// The anti-crack clock is the one gate that may stop a sale; a network
        /// failure never is (owner rule, 2026-12-03). Reads the decision the
        /// last clock sync left behind.
        /// </summary>
        private bool ClockBlocked()
        {
            return Accounts != null && Accounts.ClockDecision != null && !Accounts.ClockDecision.AllowUse;
        }

        private async System.Threading.Tasks.Task<bool> EnsureSellingAllowedAsync()
        {
            // #120 migration: a failed legacy import means local data is in a
            // repair state — never sell on top of it.
            if (_localDb.RepairState != null)
            {
                MessageBox.Show(this,
                    "ترقية البيانات المحلية تحتاج إصلاحاً — تواصل مع الدعم قبل البيع. بياناتك القديمة محفوظة كما هي.",
                    "إصلاح البيانات", MessageBoxButton.OK, MessageBoxImage.Warning);
                return false;
            }
            // #119 follow-up: re-evaluate against the clock on EVERY mutation,
            // independent of network or the refresh timer — an offline session
            // must stop selling the moment expiry/grace passes.
            // #1384: the clock term belongs here too — without it every click
            // overwrote the clock-locked mode with the licence result and a
            // shop at the hard stop sold one sale per click.
            var nowMode = ClockBlocked() ? PosMode.Locked : LicenseGuard.Evaluate(_state, DateTimeOffset.UtcNow);
            if (nowMode != _mode) { _mode = nowMode; ApplyMode(); }
            if (_mode != PosMode.Locked) return true;
            return await ExplainLockedAsync(); // a refresh may have renewed it
        }

        /// <summary>
        /// Mid-session, the shop hears the real cause and gets the action that
        /// can actually fix it: the clock heals itself on the next successful
        /// sync, while an ended licence needs a renewal - never tell a shop to
        /// sync when the answer is renew (#1376). There is no lock screen here:
        /// a modal that cannot unlock would be a dead end (#1375). Everything
        /// is awaited on the dispatcher, never blocked on it (#1380).
        /// Returns true when the licence came back and the sale may go ahead.
        /// </summary>
        private async System.Threading.Tasks.Task<bool> ExplainLockedAsync()
        {
            if (ClockBlocked())
            {
                // #1387: try once right here, so the first click heals instead
                // of the shop waiting for the next tick to notice it is online.
                if (Accounts != null)
                {
                    try { await Accounts.SyncNowAsync(); } catch { }
                    if (!ClockBlocked())
                    {
                        _mode = LicenseGuard.Evaluate(_state, DateTimeOffset.UtcNow);
                        ApplyMode();
                        return _mode != PosMode.Locked;
                    }
                }
                MessageBox.Show(this,
                    "البيع متوقف مؤقتاً لحد ما نتأكد من ساعة الجهاز.\n" +
                    "وصّل الجهاز بالإنترنت — البرنامج هيحاول المزامنة لوحده، وبعدها البيع يكمل عادي.",
                    "دلوقتي كاشير", MessageBoxButton.OK, MessageBoxImage.Warning);
                return false;
            }

            // #1383: once is a conversation, twice is nagging. After the first
            // explanation the shop gets one short line per attempt.
            if (_licencePromptShown)
            {
                var again = MessageBox.Show(this,
                    "البيع متوقف — الاشتراك محتاج تجديد. البيانات المحلية محفوظة.\n\n" +
                    "تحب تفتح شاشة الاشتراك؟",
                    "دلوقتي كاشير", MessageBoxButton.YesNo, MessageBoxImage.Warning);
                if (again == MessageBoxResult.Yes && Accounts != null)
                {
                    new SubscriptionStatusWindow(Accounts) { Owner = this }.ShowDialog();
                    if (await RefreshLicenceAsync()) return true;
                }
                return false;
            }
            _licencePromptShown = true;

            var answer = MessageBox.Show(this,
                "الاشتراك خلص أو موقوف — البيع متوقف لحد التجديد.\n" +
                "البيانات المحلية كلها محفوظة.\n\n" +
                "تحب نحدّث حالة الاشتراك من السيرفر دلوقتي؟",
                "دلوقتي كاشير", MessageBoxButton.YesNo, MessageBoxImage.Warning);
            if (answer == MessageBoxResult.Yes && await RefreshLicenceAsync()) return true;

            if (Accounts != null)
            {
                new SubscriptionStatusWindow(Accounts) { Owner = this }.ShowDialog();
                if (await RefreshLicenceAsync()) return true;
            }
            return false;
        }

        /// <summary>
        /// Re-read the subscription and take it into the state the guard reads,
        /// so a renewal bought while the till is open lets the sale continue
        /// without a restart (#1375). Awaited, never blocked: RefreshAsync
        /// resumes on this dispatcher (#1380).
        /// </summary>
        private async System.Threading.Tasks.Task<bool> RefreshLicenceAsync()
        {
            if (Accounts == null) return false;
            try
            {
                await Accounts.RefreshAsync();
            }
            catch
            {
                return false;
            }
            var sub = Accounts.Subscription;
            if (sub == null) return false;
            _state.Status = AccountStatusMap.From(sub);
            _state.ExpiresAt = sub.Lifetime || sub.IsOwnerExempt ? (DateTimeOffset?)null : sub.ExpiresAt;
            _state.Pro = sub.Entitled;
            _state.Plan = sub.Plan;
            _state.ValidatedAtUtc = DateTimeOffset.UtcNow;
            // The clock still wins: a renewal never buys past a hard stop.
            _mode = ClockBlocked() ? PosMode.Locked : LicenseGuard.Evaluate(_state, DateTimeOffset.UtcNow);
            ApplyMode();
            return _mode != PosMode.Locked;
        }

        private void ConfigureFlavor()
        {
            TitleText.Text = PosConfig.DefaultTitle;
            // Which shop, and which kind of shop: a till ringing for a grocery
            // and a pharmacy on one PC used to look identical either way
            // (owner report 2026-12-26). The type label comes from the same
            // list the create-shop screen offers.
            var shopName = _state.MerchantName ?? "";
            var shopType = ShopTypes.LabelFor(_state.MerchantType);
            StoreText.Text = _state.LocalOnly
                ? shopName + " (غير مربوط بمتجر)"
                : (shopType == null ? shopName : shopName + " • " + shopType);
            SearchHint.Text = "ابحث بالاسم أو الباركود — Enter يضيف أول نتيجة";
        }

        // ==================== SELL ====================

        private List<SearchRow> DoSearch(string q)
        {
            var rows = new List<SearchRow>();
            if (string.IsNullOrWhiteSpace(q) || q.Trim().Length < 2) return rows;
            // Store products first (stock + store price)...
            foreach (var h in _products.Search(q, 15))
            {
                rows.Add(new SearchRow
                {
                    ProductId = h.Product.Id,
                    DisplayName = h.Product.NameAr ?? h.Product.Name,
                    DisplayPrice = MoneyText.Money(h.Product.Price),
                    // A quantity, not money: 0.## on purpose, so a fractional stock reads "2.5" and not
                    // "2.50". MoneyText.Money is for money; do not fold this line into that sweep.
                    DisplayStock = h.Product.Stock.HasValue ? h.Product.Stock.Value.ToString("0.##") : "-",
                    Barcode = h.Product.Barcode,
                    Price = h.Product.Price,
                    IsMedicine = ProductCreator.IsMedicineProduct(h.Product),
                    Unit = h.Product.Unit,
                });
            }
            return rows;
        }

        private void SearchBox_TextChanged(object sender, TextChangedEventArgs e)
        {
            SearchResults.ItemsSource = DoSearch(SearchBox.Text);
        }

        private void SearchBox_KeyDown(object sender, KeyEventArgs e)
        {
            if (e.Key != Key.Enter) return;
            var rows = SearchResults.ItemsSource as List<SearchRow>;
            // Barcode scanners end with Enter: an exact barcode hit wins.
            var raw = (SearchBox.Text ?? "").Trim();
            var exact = rows == null ? null : rows.FirstOrDefault(r => r.Barcode == raw);
            AddRow(exact ?? (rows == null ? null : rows.FirstOrDefault()));
            SearchBox.SelectAll();
        }

        private void AddSelected_Click(object sender, RoutedEventArgs e)
        {
            AddRow(SearchResults.SelectedItem as SearchRow);
        }

        private void AddRow(SearchRow row)
        {
            if (row == null) return;
            var line = new SaleLine
            {
                ProductId = row.ProductId,
                Name = row.DisplayName,
                Qty = 1,
                UnitPrice = row.Price,
                DeclaredMedicine = row.IsMedicine,
                Unit = row.Unit,
            };
            try
            {
                _sale.AddLine(line);
            }
            catch (MedicineSaleRefusedException ex)
            {
                MessageBox.Show(this, ex.Message, "إضافة صنف",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            _cart.Add(line);
            RefreshTotal();
        }

        private void QuickLine_Click(object sender, RoutedEventArgs e)
        {
            var name = InputDialog.Ask(this, "صنف سريع", "اسم الصنف:", "");
            if (string.IsNullOrWhiteSpace(name)) return;
            var price = InputDialog.AskAmount(this, "صنف سريع", "السعر:", "");
            if (!price.HasValue) return;
            var qty = InputDialog.AskAmount(this, "صنف سريع", "الكمية (للوزن: بالكيلو مثل 0.5):", "1");
            if (!qty.HasValue || qty.Value <= 0) return;
            var line = new SaleLine
            {
                Name = name.Trim(),
                Qty = qty.Value,
                UnitPrice = price.Value,
                IsWeightBased = qty.Value != Math.Floor(qty.Value),
            };
            try
            {
                _sale.AddLine(line);
            }
            catch (MedicineSaleRefusedException ex)
            {
                MessageBox.Show(this, ex.Message, "صنف سريع",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            _cart.Add(line);
            RefreshTotal();
        }

        private SaleLine SelectedLine { get { return CartGrid.SelectedItem as SaleLine; } }

        private void IncQty_Click(object sender, RoutedEventArgs e) { BumpQty(1); }
        private void DecQty_Click(object sender, RoutedEventArgs e) { BumpQty(-1); }

        private void BumpQty(decimal delta)
        {
            var line = SelectedLine;
            if (line == null) return;
            if (line.Qty + delta <= 0) return;
            line.Qty += delta;
            CartGrid.Items.Refresh();
            RefreshTotal();
        }

        private void RemoveLine_Click(object sender, RoutedEventArgs e)
        {
            var idx = CartGrid.SelectedIndex;
            if (idx < 0) return;
            _sale.RemoveLineAt(idx);
            _cart.RemoveAt(idx);
            RefreshTotal();
        }

        private void Discount_Changed(object sender, TextChangedEventArgs e)
        {
            decimal d;
            // Read the box the way it is written: MoneyText.Money is invariant, so the parse
            // must be too, or "12.50" becomes 1250 on a comma-decimal Windows.
            if (MoneyText.TryParse(DiscountBox.Text, out d))
            {
                try { _sale.SetDiscount(d); } catch (ArgumentOutOfRangeException) { }
                // SetDiscount clamps to the subtotal: show the clamped value
                // back, so the box never shows a discount the sale does not have.
                // Only on a real clamp — writing back on every keystroke would
                // eat a "." the cashier is still typing.
                if (d != _sale.DiscountAmount) DiscountBox.Text = MoneyText.Money(_sale.DiscountAmount);
                RefreshTotal();
            }
        }

        private void RefreshTotal()
        {
            TotalText.Text = MoneyText.Money(_sale.Total);
            // A cart shrink re-clamps the discount inside SaleBuilder
            // (defect 4): show the clamped value back, or the box keeps
            // displaying a discount the sale no longer has. Never while
            // the cashier is typing in the box itself — Discount_Changed
            // owns that path and must not eat a half-typed number.
            if (!DiscountBox.IsFocused)
            {
                decimal shown;
                if (!MoneyText.TryParse(DiscountBox.Text, out shown) || shown != _sale.DiscountAmount)
                    DiscountBox.Text = MoneyText.Money(_sale.DiscountAmount);
            }
        }

        /// <summary>Direct qty/price edits in the cart grid (defect 2: the
        /// columns bind to SaleLine properties now, so the edit lands).
        /// The binding writes on commit, after this event, so refresh on
        /// the next dispatcher pass — the total and the re-clamped
        /// discount then read the edited line, not the pre-edit one.</summary>
        private void CartGrid_CellEditEnding(object sender, DataGridCellEditEndingEventArgs e)
        {
            Dispatcher.BeginInvoke(new Action(() =>
            {
                CartGrid.Items.Refresh();
                RefreshTotal();
            }));
        }

        private async void Pay_Click(object sender, RoutedEventArgs e)
        {
            // The guard awaits now, so the UI stays live across the refresh:
            // a second click must not start a second sale (#1380).
            if (_payBusy) return;
            _payBusy = true;
            try
            {
                await PayCoreAsync();
            }
            finally
            {
                _payBusy = false;
            }
        }

        /// <summary>
        /// The cart is a snapshot: an import or a sync pull can mark a
        /// product unavailable while its line is already rung, and search
        /// hiding it does not stop the snapshot line being paid. Available
        /// carries no reason, so it may be a licence withdrawal — re-read
        /// every line's product before the payment dialog and again after
        /// it closes (the dialog can stay open across an import), and
        /// refuse by name. The cart is left exactly as it was.
        /// </summary>
        private bool EnsureCartSellable()
        {
            var blocked = CartAvailabilityCheck.BlockedLines(_sale.Lines, _products.ById);
            if (blocked.Count > 0)
            {
                MessageBox.Show(this, CartAvailabilityCheck.RefusalMessage(blocked),
                    "صنف لم يعد متاحاً", MessageBoxButton.OK, MessageBoxImage.Warning);
                return false;
            }
            // A license proof that stopped holding while this cart was
            // open blocks its medicine lines here, by name, before the
            // payment dialog — and again after it, since this check runs
            // on both sides of the dialog. The availability re-read above
            // cannot see a quick medicine line or a proof that expired
            // with no pull in between. The rest of the cart is untouched;
            // Close() re-checks as the last defence.
            var medicineBlocked = MedicineCartCheck.BlockedLines(_sale.Lines, PharmacyLicensedNow);
            if (medicineBlocked.Count > 0)
            {
                MessageBox.Show(this,
                    MedicineCartCheck.RefusalMessage(medicineBlocked, PharmacyLicenseNow(), DateTimeOffset.UtcNow),
                    "بيع الأدوية واقف", MessageBoxButton.OK, MessageBoxImage.Warning);
                return false;
            }
            return true;
        }

        private async System.Threading.Tasks.Task PayCoreAsync()
        {
            if (!await EnsureSellingAllowedAsync()) return;
            if (_sale.Lines.Count == 0)
            {
                CartNote.Text = "الفاتورة فارغة";
                return;
            }
            if (!EnsureCartSellable()) return;
            // The payload carries the server shift id when known, else the
            // local shift op id — the sync engine rewrites it through the
            // shift map before pushing (#117).
            _sale.ShiftId = _serverShiftId ?? _currentShiftId;
            var dlg = new PaymentDialog(_sale, () => _customers, _dataDir) { Owner = this };
            if (dlg.ShowDialog() != true) return;

            // #119 follow-up: the dialog can stay open across a grace cutoff
            // or a suspension — re-evaluate the license AFTER it closes and
            // BEFORE anything is committed.
            if (!await EnsureSellingAllowedAsync()) return;
            if (!EnsureCartSellable()) return;

            // The drawer opens by itself for the first sale of the day. A sale must
            // never wait for a cash count (fail-open), but a sale rung outside a shift
            // is invisible to reconciliation: cashier_daily_close sums only the sales
            // carrying that shift id, so a shop that forgot to open one reconciled
            // nothing and was never told. Opening here, after the dialog confirmed and
            // before the commit, means a cancelled sale leaves no empty shift behind.
            var shiftNotice = EnsureShiftForSale();
            _sale.ShiftId = _serverShiftId ?? _currentShiftId;

            // A brand-new customer from the payment dialog gets a stable
            // client id (the op id); the sale already references it (#118).
            if (dlg.NewCustomer != null)
            {
                _localDb.Outbox.Enqueue(OutboxPayloads.Customer(dlg.NewCustomer.NewCustomerName,
                    dlg.NewCustomer.NewCustomerPhone, null, dlg.NewCustomerClientId));
            }

            var op = OutboxPayloads.Sale(_sale);
            // #120: outbox op + journal row in ONE transaction — a crash
            // cannot record a sale without its outbox op. The catalogue
            // rides in the same transaction (defect 6): the local balance
            // drops with the sale instead of waiting for a pull.
            var oversold = _localDb.CommitSale(op, _sale, _currentShiftId, _products.DbPath);
            if (oversold.Count > 0)
            {
                // Explicit warning, never a block: no owner decision says
                // the till may refuse a sale past the local balance, so
                // the sale above already recorded and the balance went
                // negative until the next pull. The cashier is told by
                // name so the shelf/count can be checked.
                var lines = new List<string>();
                foreach (var o in oversold)
                    lines.Add(o.Name + ": اتباع " + o.Requested.ToString("0.##") +
                        " والرصيد المحلي كان " + o.AvailableBefore.ToString("0.##"));
                MessageBox.Show(this,
                    "تنبيه مخزون: البيع اتسجل عادي، لكن الأصناف دي اتباعت فوق الرصيد المحلي:\n" +
                    string.Join("\n", lines),
                    "تنبيه مخزون", MessageBoxButton.OK, MessageBoxImage.Warning);
            }
            // The balances on screen just moved: re-read them.
            SearchResults.ItemsSource = DoSearch(SearchBox.Text);
            if (!string.IsNullOrWhiteSpace(StockSearchBox.Text))
                StockResults.ItemsSource = DoSearch(StockSearchBox.Text);

            var receiptCtx = new ReceiptBuilder.Context
            {
                StoreName = _state.MerchantName,
                StorePhone = _state.MerchantPhone,
                StoreAddress = _state.MerchantAddress,
                SaleId = op.OpId.Substring(0, 8),
                When = DateTimeOffset.Now,
                CustomerName = _sale.CustomerName,
            };
            // Seller, till name and shop details from the cached profile. Whoever is
            // signed in at the till is named: the owner, or the staff member the switch
            // screen signed in. No staff session means the owner session rings the sale.
            // The shop's own scope folder: the profile and the pictures are cached there,
            // so the paper prints what was fetched and no other account can read it.
            var dataDir = _dataDir;
            var staff = _staffSwitch == null ? null : _staffSwitch.CurrentStaff;
            Delwaqty.Pos.Core.Sales.ReceiptContext.Fill(receiptCtx,
                Delwaqty.Pos.Core.Sales.ReceiptProfile.Load(dataDir),
                staff == null,
                staff == null ? null : staff.FullName,
                staff == null ? null : staff.Role);
            var receipt = ReceiptBuilder.Build(receiptCtx, _sale);
            var phone = dlg.NewCustomer != null
                ? dlg.NewCustomer.NewCustomerPhone
                : (_sale.CustomerId != null
                    ? (_customers.FirstOrDefault(c => c.Id == _sale.CustomerId) ?? new PullApplier.PosCustomer()).Phone
                    : null);

            var saleStatus = _state.LocalOnly
                ? "تم تسجيل الفاتورة على هذا الجهاز — الجهاز غير مربوط بمتجر، فلا تُرفع."
                : "تم تسجيل الفاتورة (تُرفع عند الاتصال)";
            // The shift line must survive the sale's own status: it is the only place
            // the cashier is told the drawer opened with a zero float and can fix it.
            StatusText.Text = shiftNotice == null ? saleStatus : saleStatus + " — " + shiftNotice;
            ClearCart();
            UpdateSyncBadge();
            RefreshShiftSales();
            RefreshExpectedCash();
            var logoFile = Delwaqty.Pos.Core.Sales.ReceiptAssets.LogoPath(dataDir);
            var header = Delwaqty.Pos.Core.Sales.ReceiptHeader.Resolve(
                Delwaqty.Pos.Core.Sales.ReceiptProfile.Load(dataDir)?.LogoMode,
                System.IO.File.Exists(logoFile));
            new ReceiptWindow(receipt, phone, logoFile, header) { Owner = this }.ShowDialog();
            // The drawer opens once the sale is on the books, AFTER the receipt: the
            // paper is what the customer is waiting for, and the pulse blocks in the
            // spooler. A failure only warns; it never blocks anything.
            PulseDrawerAfterSale();
        }

        /// <summary>The app owns the staff switch; the sale path reads it for the paper.</summary>
        public void AttachStaff(StaffSwitch staffSwitch) { _staffSwitch = staffSwitch; }

        private void SwitchStaff_Click(object sender, RoutedEventArgs e)
        {
            if (_staffSwitch == null)
            {
                MessageBox.Show(this, "تسجيل دخول الموظفين غير متاح على هذا الجهاز بعد.",
                    "الموظفون", MessageBoxButton.OK, MessageBoxImage.Information);
                return;
            }
            _staffSwitch.Show(this);
        }

        /// <summary>
        /// Show the shop's InstaPay QR to the customer, full screen (owner decision: the
        /// QR never prints). The selling screen owns the button; this is what it calls.
        /// The amount shown is the current sale total, discount included (R4-C06); the
        /// QR window hides the amount line when the cart is empty.
        /// </summary>
        public void ShowInstaPayQr()
        {
            InstaPayQr.Show(this, _dataDir, _sale.Total);
        }

        private void ShowQr_Click(object sender, RoutedEventArgs e) { ShowInstaPayQr(); }

        private void ClearCart_Click(object sender, RoutedEventArgs e) { ClearCart(); }

        private void ClearCart()
        {
            _cart.Clear();
            _sale.Reset();
            DiscountBox.Text = "0";
            CartNote.Text = "";
            RefreshTotal();
        }

        // ==================== STOCK ====================

        private void StockSearch_TextChanged(object sender, TextChangedEventArgs e)
        {
            StockResults.ItemsSource = DoSearch(StockSearchBox.Text);
        }

        private void RecordCount_Click(object sender, RoutedEventArgs e)
        {
            var row = StockResults.SelectedItem as SearchRow;
            decimal counted;
            if (row == null || row.ProductId == null)
            {
                StatusText.Text = "اختر صنفاً مسجلاً وأدخل الكمية الفعلية";
                return;
            }
            if (!MoneyText.TryParse(CountedBox.Text, out counted) || counted < 0)
            {
                StatusText.Text = "أدخل الكمية الفعلية بالأرقام بنقطة عشرية (مثال: 2.5)";
                return;
            }
            _localDb.Outbox.Enqueue(OutboxPayloads.StockCount(row.ProductId, counted, "جرد يدوي"));
            var cached = _products.ById(row.ProductId);
            if (cached != null)
            {
                cached.Stock = counted;
                cached.ImportOverride = ImportOverride.WithField(cached.ImportOverride, "stock", counted);
                _products.Upsert(cached);
            }
            StatusText.Text = "سُجل جرد: " + row.DisplayName;
            UpdateSyncBadge();
            StockResults.ItemsSource = DoSearch(StockSearchBox.Text);
        }

        private void AddProduct_Click(object sender, RoutedEventArgs e)
        {
            var creator = new ProductCreator(_sync, _state.MerchantId, _state.LocalOnly);
            creator.PharmacyLicensedProvider = PharmacyLicensedNow;
            // Local-only selling has no server to authenticate against, so the
            // dialog must not demand a session before adding an item.
            System.Func<System.Threading.Tasks.Task<bool>> sessionCheck =
                _state.LocalOnly ? null : (System.Func<System.Threading.Tasks.Task<bool>>)EnsureSession;
            var dlg = new AddProductDialog(creator, _products, sessionCheck) { Owner = this };
            if (dlg.ShowDialog() == true)
            {
                StatusText.Text = "تمت إضافة الصنف إلى متجرك على المنصة";
                SearchResults.ItemsSource = DoSearch(SearchBox.Text);
                StockResults.ItemsSource = DoSearch(StockSearchBox.Text);
            }
        }

        /// <summary>
        /// The import door: a shop with five hundred products picks a file instead of typing five
        /// hundred products. The window owns the whole flow and writes through the till's own
        /// catalogue, so what it previewed is what it keeps.
        /// </summary>
        private void ImportCatalog_Click(object sender, RoutedEventArgs e)
        {
            var dlg = new CatalogImportWindow(_products, PharmacyLicenseNow) { Owner = this };
            dlg.ShowDialog();
            if (!dlg.Imported) return;
            StatusText.Text = "تم استيراد الأصناف — الجديدة هتتنشر للمنصة مع التشغيل الجاى، وتعديلات الموجودة محفوظة على الجهاز ده لحد الرفع";
            SearchResults.ItemsSource = DoSearch(SearchBox.Text);
            StockResults.ItemsSource = DoSearch(StockSearchBox.Text);
        }

        /// <summary>
        /// The reorder list: tracked products at or below the alert threshold, from the local
        /// catalogue only. Read-only and offline; the supplier order is copied, never sent.
        /// </summary>
        private void LowStock_Click(object sender, RoutedEventArgs e)
        {
            new LowStockWindow(_products) { Owner = this }.ShowDialog();
        }

        /// <summary>1375: platform orders at the till — start preparing, scan the captain QR.</summary>
        private void Orders_Click(object sender, RoutedEventArgs e)
        {
            new OrdersWindow(_sync, _state.MerchantId, EnsureSession) { Owner = this }.ShowDialog();
        }

        private async void PriceChange_Click(object sender, RoutedEventArgs e)
        {
            if (!await EnsureSellingAllowedAsync()) return; // price mutation: license-gated
            var row = StockResults.SelectedItem as SearchRow;
            if (row == null || row.ProductId == null) { StatusText.Text = "اختر صنفاً مسجلاً أولاً"; return; }
            var price = InputDialog.AskAmount(this, "تغيير السعر", "السعر الجديد:", MoneyText.Money(row.Price));
            if (!price.HasValue) return;
            _localDb.Outbox.Enqueue(OutboxPayloads.PriceChange(row.ProductId, price.Value, "manual"));
            var cached = _products.ById(row.ProductId);
            if (cached != null)
            {
                cached.Price = price.Value;
                cached.ImportOverride = ImportOverride.WithField(cached.ImportOverride, "price", price.Value);
                _products.Upsert(cached);
            }
            StatusText.Text = "سُجل تغيير سعر: " + row.DisplayName;
            UpdateSyncBadge();
            StockResults.ItemsSource = DoSearch(StockSearchBox.Text);
        }

        private void BulkPrice_Click(object sender, RoutedEventArgs e)
        {
            var pct = InputDialog.AskAmount(this, "زيادة أسعار جماعية",
                "نسبة الزيادة % (مثال 10):", "");
            if (!pct.HasValue || pct.Value <= 0) return;
            if (MessageBox.Show(this, "ستُرفع أسعار كل الأصناف المتاحة بنسبة " + pct.Value + "%. متابعة؟",
                    "زيادة أسعار", MessageBoxButton.YesNo, MessageBoxImage.Question) != MessageBoxResult.Yes)
                return;
            _localDb.Outbox.Enqueue(OutboxPayloads.BulkPricePct(pct.Value));
            StatusText.Text = "سُجلت زيادة " + pct.Value + "% (تُطبق عند المزامنة)";
            UpdateSyncBadge();
        }

        // ==================== CUSTOMERS & DEBTS ====================

        private void SaveCustomer_Click(object sender, RoutedEventArgs e)
        {
            if (string.IsNullOrWhiteSpace(CustomerNameBox.Text))
            {
                StatusText.Text = "اكتب اسم العميل";
                return;
            }
            _localDb.Outbox.Enqueue(OutboxPayloads.Customer(CustomerNameBox.Text.Trim(),
                (CustomerPhoneBox.Text ?? "").Trim(), null));
            StatusText.Text = "حُفظ العميل (يُرفع عند الاتصال)";
            CustomerNameBox.Clear(); CustomerPhoneBox.Clear();
            UpdateSyncBadge();
        }

        private void DebtPayment_Click(object sender, RoutedEventArgs e)
        {
            // License-gate EXEMPTION (deliberate, review #119): recording a
            // customer's repayment is a recovery op — it only reduces what is
            // owed and never sells stock, so it stays available while locked.
            // Selling, stock intake and price changes ARE gated; reversals
            // (void below) and recoveries (here) are not.
            var c = CustomersGrid.SelectedItem as PullApplier.PosCustomer;
            if (c == null) { StatusText.Text = "اختر عميلاً من القائمة"; return; }
            var amount = InputDialog.AskAmount(this, "تحصيل دفعة",
                "المبلغ المحصل من " + c.Name + " (دينه الحالي " + MoneyText.Money(c.Balance) + "):", "");
            if (!amount.HasValue || amount.Value <= 0) return;
            var op = OutboxPayloads.DebtPayment(c.Id, amount.Value, null);
            // The cash enters the drawer now, so expected cash at close must count it:
            // journal it against the open shift in the same transaction as the op.
            _localDb.Tx(() =>
            {
                _localDb.Outbox.Enqueue(op);
                _localDb.CashMovements.Record(op.OpId, _currentShiftId,
                    CashMovementsLog.DebtCash, amount.Value);
            });
            StatusText.Text = "سُجلت دفعة " + MoneyText.Money(amount.Value) + " من " + c.Name +
                (_currentShiftId == null
                    ? " — مفيش وردية مفتوحة، فالمبلغ ده يدخل فى عهدة الوردية الجاية"
                    : "");
            RefreshExpectedCash();
            UpdateSyncBadge();
        }

        // ==================== SHIFTS ====================

        private string ShiftPath { get { return Path.Combine(_dataDir, "shift.json"); } }

        private void LoadShiftState()
        {
            try
            {
                if (File.Exists(ShiftPath))
                {
                    var parts = File.ReadAllText(ShiftPath).Split('|');
                    if (parts.Length >= 2)
                    {
                        _currentShiftId = parts[0].Length > 0 ? parts[0] : null;
                        _currentFloat = ReadStateMoney(parts[1]);
                        if (parts.Length >= 3) _serverShiftId = parts[2].Length > 0 ? parts[2] : null;
                        // Older builds stored a single pending close cash here
                        // (#117 removed the scalar — closes are queued ops now).
                        if (parts.Length >= 4)
                        {
                            decimal pc;
                            if (TryReadStateMoney(parts[3], out pc) &&
                                (_serverShiftId ?? _currentShiftId) != null)
                            {
                                _localDb.Outbox.Enqueue(OutboxPayloads.DailyClose(
                                    _serverShiftId ?? _currentShiftId, pc));
                            }
                        }
                    }
                }
            }
            catch { _currentShiftId = null; _serverShiftId = null; }
            RefreshShiftUi();
        }

        private void SaveShiftState()
        {
            if (_currentShiftId == null)
            {
                if (File.Exists(ShiftPath)) File.Delete(ShiftPath);
                return;
            }
            // Written invariant, not in the current culture: this file outlives a Windows
            // locale change, and "+ _currentFloat +" on a comma-decimal machine wrote "500,5",
            // which the invariant reader below would then have to guess at.
            File.WriteAllText(ShiftPath,
                (_currentShiftId ?? "") + "|" +
                _currentFloat.ToString(CultureInfo.InvariantCulture) + "|" +
                (_serverShiftId ?? ""));
        }

        /// <summary>
        /// The figure in shift.json, read the way it was written.
        ///
        /// Invariant first: that is what SaveShiftState writes now, so a locale change between
        /// shifts cannot reinterpret a float already on disk. The current-culture read is the
        /// legacy path only - builds before this wrote the float in whatever culture the till
        /// had - and it cannot misread a file this build wrote, because an invariant figure
        /// carries no group separator to be split on. A figure neither can read is 0, as it
        /// always was; the shift id and the server id are still recovered around it.
        /// </summary>
        private static bool TryReadStateMoney(string s, out decimal v)
        {
            if (MoneyText.TryParse(s, out v)) return true;
            return decimal.TryParse(s, NumberStyles.Number, CultureInfo.CurrentCulture, out v);
        }

        private static decimal ReadStateMoney(string s)
        {
            decimal v;
            return TryReadStateMoney(s, out v) ? v : 0m;
        }

        private void RefreshShiftUi()
        {
            ShiftStateText.Text = _currentShiftId == null
                ? "لا توجد وردية مفتوحة — افتح وردية لتجميع مبيعات اليوم"
                : "وردية مفتوحة (مرجع " + _currentShiftId.Substring(0, Math.Min(8, _currentShiftId.Length)) + ")";
            RefreshExpectedCash();
        }

        private void RefreshExpectedCash()
        {
            if (_currentShiftId == null)
            {
                ExpectedCashText.Text = "-";
                ExpectedCashNoteText.Text = "";
                return;
            }
            var result = ExpectedCashNow(null, out var debtBackfilled);
            ExpectedCashText.Text = MoneyText.Money(result.ExpectedCash);
            var note = "يشمل مرتجع كاش −" + MoneyText.Money(result.CashReturned) +
                       " وتحصيل دين +" + MoneyText.Money(result.DebtCashCollected) +
                       " من سجل الجهاز.";
            if (!debtBackfilled)
                note += " الوردية دى مفتوحة من جهاز تانى أو قبل التحديث، فتحصيل دين أو مرتجع" +
                        " حصل قبل كده ممكن ما يكونش داخل — وعند التقفيل هيتقارن رقم المرتجع مع الخادم ويتقال لو اختلف.";
            ExpectedCashNoteText.Text = note;
        }

        /// <summary>Expected drawer cash from every local source: float + cash sales
        /// - return cash out + debt cash in. Debt collected before the movements
        /// journal existed is backfilled from the outbox; debtBackfilled=false means
        /// this device never queued the shift_open, so older collections on another
        /// device cannot be ruled out and the caller must say so.</summary>
        private DailyCloseCalculator.Result ExpectedCashNow(decimal? closing, out bool debtBackfilled)
        {
            debtBackfilled = _localDb.CashMovements.BackfillDebtFromOutbox(_currentShiftId);
            var moves = _localDb.CashMovements.TotalsForShift(_currentShiftId);
            return DailyCloseCalculator.Compute(_currentFloat,
                _localDb.Sales.CloseRecordsFor(_currentShiftId), closing,
                moves.CashReturned, moves.DebtCashCollected);
        }

        /// <summary>
        /// Open a shift with a zero float when a sale is about to be committed and no
        /// shift is open. Fail-open by design: it can only add a shift, never stop the
        /// sale. The cashier can still open one by hand with the real float first.
        /// </summary>
        private string EnsureShiftForSale()
        {
            if (_currentShiftId != null) return null;
            OutboxOp op;
            try
            {
                op = OutboxPayloads.ShiftOpen(0);
                _localDb.Outbox.Enqueue(op);
            }
            catch
            {
                // The customer has already paid: a shift that cannot be opened must
                // never take the sale down with it. The sale commits without a shift
                // and the badge keeps saying there is none.
                _currentShiftId = null;
                _serverShiftId = null;
                return "الوردية ما اتسجلتش — البيع شغال. افتح الوردية من زرها قبل التقفيل.";
            }

            // The opening is durable from here. A state file that cannot be written
            // must not take the id with it: clearing it left a queued shift_open that
            // no sale pointed at, and the next sale queued a second opening for the
            // same drawer. Both then uploaded, and the drawer was reconciled twice.
            _currentShiftId = op.OpId;   // local id; the server id is mapped on sync (#117)
            _serverShiftId = null;
            _currentFloat = 0;
            var saved = TrySaveShiftState();
            RefreshShiftUi();
            return saved
                ? "فتحت وردية تلقائياً بعهدة 0 — اكتب العهدة من خانتها لو الدرج فيه نقدية."
                : "فتحت وردية تلقائياً بعهدة 0، وملف الوردية مش اتكتب — لو الدرج فيه نقدية اكتبها من خانتها.";
        }

        /// <summary>SaveShiftState that reports instead of throwing into the sale path.</summary>
        private bool TrySaveShiftState()
        {
            try
            {
                SaveShiftState();
                return true;
            }
            catch
            {
                return false;
            }
        }

        private void OpenShift_Click(object sender, RoutedEventArgs e)
        {
            decimal floatAmount;
            if (!MoneyText.TryParse(FloatBox.Text, out floatAmount) || floatAmount < 0)
            {
                // A float that cannot be read must not become a zero float. This figure is what
                // DailyCloseCalculator uses for expected cash at close, so a silent zero makes the
                // drawer wrong for the whole shift, and the cashier never learns why. Refuse here,
                // visibly, and leave the shift exactly as it was.
                StatusText.Text = "العهدة مش مقروءة — اكتب المبلغ بالأرقام بنقطة عشرية (مثال: 500.50)";
                return;
            }
            if (_currentShiftId != null)
            {
                // A shift that opened itself on the first sale carries a zero float, and
                // the drawer's starting cash was lost from expected cash at close. While
                // the opening has not been uploaded the queued payload is rewritten, so
                // the server closes on the real figure. Once it has synced, the figure
                // rides on the close itself (DailyClose carries _currentFloat), so the
                // server takes the corrected one when the shift ends.
                var before = _currentFloat;
                var pending = _localDb.Outbox.IsPending(_currentShiftId);
                if (pending)
                    _localDb.Outbox.UpdatePayload(_currentShiftId, OutboxPayloads.ShiftOpen(floatAmount).PayloadJson);
                _currentFloat = floatAmount;
                TrySaveShiftState();
                RefreshShiftUi();
                UpdateSyncBadge();
                StatusText.Text = pending
                    ? "تعدّلت عهدة الوردية المفتوحة إلى " + MoneyText.Money(floatAmount)
                    : "الوردية اتسجلت على السيرفر بعهدة " + MoneyText.Money(before) +
                      "، والعهدة اللي كتبتها (" + MoneyText.Money(floatAmount) + ") هتتسجل على السيرفر عند قفل الوردية.";
                return;
            }
            var op = OutboxPayloads.ShiftOpen(floatAmount);
            _localDb.Outbox.Enqueue(op);
            _currentShiftId = op.OpId;   // local id; the server id is mapped on sync (#117)
            _serverShiftId = null;
            _currentFloat = floatAmount;
            SaveShiftState();
            RefreshShiftUi();
            UpdateSyncBadge();
            StatusText.Text = "فُتحت وردية بعهدة " + MoneyText.Money(floatAmount);
        }

        private bool _closeBusy;

        private async void CloseShift_Click(object sender, RoutedEventArgs e)
        {
            if (_closeBusy) return;
            if (_currentShiftId == null) { CloseResultText.Text = "لا توجد وردية مفتوحة"; return; }
            decimal closing;
            if (!MoneyText.TryParse(ClosingCashBox.Text, out closing) || closing < 0)
            {
                CloseResultText.Text = "أدخل النقدية الفعلية بالأرقام بنقطة عشرية (مثال: 500.50)";
                return;
            }
            _closeBusy = true;
            try
            {
            var closingShiftId = _currentShiftId;
            var result = ExpectedCashNow(closing, out var debtBackfilled);
            // Returns are online-only, but the server's open_shift_cash_returned
            // sums every open shift of the merchant (984), and no constraint limits
            // a merchant to one open shift (442 is per staff member; owner shifts
            // carry no staff id). Replacing this shift's journal figure with that
            // aggregate would subtract another shift's returns from this drawer.
            // So the journal figure stands, and the server figure is a named
            // cross-check warning only.
            var returnsNote = "تنبيه: رقم المرتجع من سجل الجهاز ده بس، ما اتراجعش مع الخادم (مفيش اتصال أو الوردية لسه ما وصلتش) — مرتجع من جهاز تانى أو قبل التحديث ممكن يغيّر الفرق. ";
            if (!_state.LocalOnly && _serverShiftId != null)
            {
                try
                {
                    if (await EnsureSession())
                    {
                        var list = Delwaqty.Pos.Core.Returns.ReturnsList.Parse(
                            await _sync.ReturnsList(_state.MerchantId));
                        if (list.Ok)
                        {
                            var check = DailyCloseCalculator.ReturnsCrossCheck(
                                result.CashReturned, list.OpenShiftCashReturned);
                            if (check == 0)
                                returnsNote = "رقم المرتجع مراجَع مع الخادم ومتطابق. ";
                            else if (check > 0)
                                returnsNote = "تنبيه: الخادم شايف مرتجع كاش أكبر من سجل الجهاز ده بمقدار " +
                                    MoneyText.Money(list.OpenShiftCashReturned - result.CashReturned) +
                                    " — ممكن مرتجع من جهاز تانى فى نفس الوردية أو من وردية تانية مفتوحة، " +
                                    "فما اتخصمش من متوقع الوردية دى. راجعه قبل ما تعتمد الفرق. ";
                            else
                                returnsNote = "تنبيه: مرتجع الخادم أقل من سجل الجهاز ده بمقدار " +
                                    MoneyText.Money(result.CashReturned - list.OpenShiftCashReturned) +
                                    " — الرقم المخصوم هو سجل الجهاز. ";
                        }
                    }
                }
                catch (Exception) { /* offline: journal figure + the note above */ }
            }
            if (_currentShiftId != closingShiftId)
            {
                CloseResultText.Text = "الوردية اتغيرت أثناء مراجعة الخادم — راجع النقدية وقفّل من جديد.";
                return;
            }
            // #117: always queue the close immediately, keyed by whichever
            // shift id we know. The sync engine resolves a local id through
            // the shift map after the shift_open op syncs — no scalar state,
            // so a second shift works the same way.
            _localDb.Outbox.Enqueue(OutboxPayloads.DailyClose(_serverShiftId ?? _currentShiftId, closing, _currentFloat));
            CloseResultText.Text =
                "مبيعات: " + MoneyText.Money(result.SalesTotal) + " (" + result.SaleCount + " فاتورة)\n" +
                "مرتجع كاش: −" + MoneyText.Money(result.CashReturned) +
                "  تحصيل دين كاش: +" + MoneyText.Money(result.DebtCashCollected) + "\n" +
                "متوقع: " + MoneyText.Money(result.ExpectedCash) + "  فعلي: " + MoneyText.Money(closing) +
                "  فرق: " + MoneyText.Money(result.Difference ?? 0) + "\n" +
                returnsNote +
                (debtBackfilled
                    ? ""
                    : "وتحصيل دين حصل على جهاز تانى أو قبل التحديث ممكن ما يكونش داخل. ") +
                "سيُقفل على الخادم عند الاتصال." +
                // 856: the end of the day is where the owner reads what happened, so a
                // write the server answered for good is counted here too, not only in a
                // badge nobody opens. "لم تُعَد المحاولة", not "رفضها الخادم": a close
                // answered SHIFT_NOT_OPEN may have landed, and the detail line says so.
                (_localDb.Outbox.RejectedCount() > 0
                    ? "\n" + _localDb.Outbox.RejectedCount() +
                      " عملية لم تُعَد المحاولة — راجع تفاصيل المزامنة."
                    : "");
            _currentShiftId = null;
            _serverShiftId = null;
            _currentFloat = 0;
            SaveShiftState();
            ClosingCashBox.Clear();
            RefreshShiftUi();
            RefreshShiftSales();
            UpdateSyncBadge();
            }
            finally { _closeBusy = false; }
        }

        public sealed class ShiftSaleRow
        {
            public string OpId;
            public string ShortId { get; set; }
            public string Total { get; set; }
            public string CustomerName { get; set; }
            public string StatusAr { get; set; }
        }

        private void RefreshShiftSales()
        {
            var rows = (_currentShiftId == null ? _localDb.Sales.Recent(50) : _localDb.Sales.SalesForShift(_currentShiftId))
                .Select(s => new ShiftSaleRow
                {
                    OpId = s.OpId,
                    ShortId = s.OpId.Substring(0, Math.Min(8, s.OpId.Length)),
                    Total = MoneyText.Money(s.Total),
                    CustomerName = s.CustomerName,
                    StatusAr = s.Status == "voided" ? "ملغاة" : "مكتملة",
                }).ToList();
            ShiftSalesGrid.ItemsSource = rows;
        }

        private async void VoidSale_Click(object sender, RoutedEventArgs e)
        {
            // License-gate EXEMPTION (deliberate, review #119): a void is a
            // reversal — it restores stock and must stay possible while
            // locked, or locked shops could never correct a mistaken sale.
            var row = ShiftSalesGrid.SelectedItem as ShiftSaleRow;
            if (row == null) { StatusText.Text = "اختر فاتورة أولاً"; return; }
            if (row.StatusAr == "ملغاة") { StatusText.Text = "الفاتورة ملغاة بالفعل"; return; }
            // 856: a sale that has a return on it can no longer be voided, and the server refuses that
            // void. Without this check the till would mark the sale voided locally and the outbox would
            // retry it forever. The check is best effort ONLY: if it cannot be made (offline, expired
            // session, any refusal) the void goes ahead exactly as before, because a void must never
            // depend on the network — a locked or offline shop still has to correct a mistaken sale.
            if (!_state.LocalOnly)
            {
                try
                {
                    if (await EnsureSession())
                    {
                        var pre = Delwaqty.Pos.Core.Returns.ReturnableSale.Parse(
                            await _sync.SaleReturnable(_state.MerchantId, row.OpId));
                        if (pre.Ok && pre.Returns.Count > 0)
                        {
                            StatusText.Text = "لا يمكن إلغاء فاتورة عليها مرتجع. افتح سجل المرتجعات وألغِ المرتجع أولاً.";
                            return;
                        }
                    }
                }
                catch (Exception) { /* no answer: the void goes ahead, as before */ }
            }
            var reason = InputDialog.Ask(this, "إلغاء فاتورة", "سبب الإلغاء:", "خطأ في الإدخال");
            if (reason == null) return;
            // #120: void op + journal mark, atomically.
            _localDb.VoidSale(OutboxPayloads.SaleVoid(row.OpId, reason), row.OpId);
            StatusText.Text = "سُجل إلغاء الفاتورة (يُرفع عند الاتصال)";
            RefreshShiftSales();
            RefreshExpectedCash();
            UpdateSyncBadge();
        }

        // ==================== RETURNS (856) ====================

        // A return is ONLINE ONLY. Cash leaves the drawer at the moment of the return, so the till
        // shows the server's answer first and writes nothing locally. No queue, no "pending" state:
        // a queued return could be refused after the money was already handed back.
        // The owner session is the only one that can call it today: staff sign-in is not wired into
        // the till yet, so the server answers "Not authorized" for a staff identity. That is a gap,
        // not a permissions defect; do not open it to a staff role.
        private async void ReturnItems_Click(object sender, RoutedEventArgs e)
        {
            var row = ShiftSalesGrid.SelectedItem as ShiftSaleRow;
            if (row == null) { StatusText.Text = "اختر فاتورة أولاً"; return; }
            if (row.StatusAr == "ملغاة") { StatusText.Text = Delwaqty.Pos.Core.Returns.ReturnMessages.LocallyVoided; return; }
            if (_state.LocalOnly) { StatusText.Text = Delwaqty.Pos.Core.Returns.ReturnMessages.NotLinked; return; }
            try
            {
                if (!await EnsureSession()) { StatusText.Text = Delwaqty.Pos.Core.Returns.ReturnMessages.NoConnection; return; }
                var sale = Delwaqty.Pos.Core.Returns.ReturnableSale.Parse(await _sync.SaleReturnable(_state.MerchantId, row.OpId));
                if (!sale.Ok) { StatusText.Text = Delwaqty.Pos.Core.Returns.ReturnMessages.Arabic(sale.Code); return; }
                async System.Threading.Tasks.Task<Delwaqty.Pos.Core.Returns.ReturnResult> SendReturn(
                    List<Delwaqty.Pos.Core.Returns.ReturnPick> picks, string reason)
                {
                    return Delwaqty.Pos.Core.Returns.ReturnResult.Parse(await _sync.ReturnSale(
                        _state.MerchantId, row.OpId,
                        Delwaqty.Pos.Core.Returns.ReturnLines.Json(picks), reason, Guid.NewGuid().ToString()));
                }

                var dlg = new ReturnDialog(sale) { Owner = this };
                if (dlg.ShowDialog() != true) return;
                var res = await SendReturn(dlg.Picks, dlg.Reason);
                // 999: a line whose share of the money rounds to zero comes back named, with its
                // refundable quantity. Offer the whole remaining line - the only selection whose
                // cumulative rounding can still pay out what is left on it - and, if even that has
                // no money, offer the explicit goods-only return. Nothing is written until the
                // cashier says yes, and every attempt is a fresh op, so a refusal leaves no trace.
                for (var attempt = 0; !res.Ok && res.Code == "ZERO_VALUE_LINE" && attempt <= dlg.Picks.Count; attempt++)
                {
                    var pick = dlg.Picks.Find(x => x.LineIndex == res.LineIndex);
                    if (pick == null) break;
                    var refundable = res.RefundableQty ?? pick.RefundableQty;
                    if (MessageBox.Show(this, Delwaqty.Pos.Core.Returns.ReturnMessages.FullLineOffer(pick.Name, refundable),
                            "مرتجع", MessageBoxButton.YesNo, MessageBoxImage.Question) != MessageBoxResult.Yes)
                    {
                        StatusText.Text = Delwaqty.Pos.Core.Returns.ReturnMessages.NothingWritten;
                        return;
                    }
                    pick.Qty = Delwaqty.Pos.Core.Returns.ReturnLines.QtyText(refundable);
                    res = await SendReturn(dlg.Picks, dlg.Reason);
                    if (res.Ok) break;
                    if (res.Code != "ZERO_VALUE_LINE" || res.LineIndex != pick.LineIndex) continue;
                    if (MessageBox.Show(this, Delwaqty.Pos.Core.Returns.ReturnMessages.ZeroValueOffer(pick.Name, refundable),
                            "مرتجع", MessageBoxButton.YesNo, MessageBoxImage.Warning) != MessageBoxResult.Yes)
                    {
                        StatusText.Text = Delwaqty.Pos.Core.Returns.ReturnMessages.NothingWritten;
                        return;
                    }
                    pick.ZeroValue = true;
                    res = await SendReturn(dlg.Picks, dlg.Reason);
                }
                if (!res.Ok)
                {
                    StatusText.Text = Delwaqty.Pos.Core.Returns.ReturnMessages.Arabic(res.Code, res.RefundableQty);
                    return;
                }
                // Cash left the drawer: journal the server's refund_cash against the
                // open shift so expected cash at close subtracts it even offline.
                // Keyed by return id, so a duplicate answer never counts twice.
                _localDb.CashMovements.Record(res.ReturnId, _currentShiftId,
                    CashMovementsLog.ReturnCash, res.RefundCash);
                RefreshExpectedCash();
                var dataDir = _dataDir;
                var profile = Delwaqty.Pos.Core.Sales.ReceiptProfile.Load(dataDir);
                var text = Delwaqty.Pos.Core.Returns.ReturnReceiptBuilder.Build(
                    _state.MerchantName, _state.MerchantPhone, _state.MerchantAddress,
                    row.ShortId, DateTimeOffset.Now, res);
                StatusText.Text = res.TotalRefund == 0m
                    ? "تم المرتجع رقم " + res.Number + " — بدون مبلغ: الأصناف رجعت للمخزون ولم يُدفع للعميل شيء."
                    : "تم المرتجع رقم " + res.Number + " — نقداً من الدرج: " +
                      MoneyText.Money(res.RefundCash) +
                      (res.CommissionFlag ? " — راجع ملاحظة العمولة في سجل المرتجعات" : "");
                var logoFile = Delwaqty.Pos.Core.Sales.ReceiptAssets.LogoPath(dataDir);
                var header = Delwaqty.Pos.Core.Sales.ReceiptHeader.Resolve(
                    profile == null ? null : profile.LogoMode, System.IO.File.Exists(logoFile));
                new ReceiptWindow(text, null, logoFile, header) { Owner = this }.ShowDialog();
            }
            catch (RpcException ex)
            {
                // The server answered with an error status: it said no, and nothing was written.
                StatusText.Text = ex.Body != null && ex.Body.Contains("Not authorized")
                    ? "المرتجع متاح لحساب المالك فقط حالياً. لم يُسجَّل شيء."
                    : "رفض الخادم المرتجع (" + ex.StatusCode + "). لم يُسجَّل شيء ولا تدفع للعميل.";
            }
            catch (Exception)
            {
                StatusText.Text = Delwaqty.Pos.Core.Returns.ReturnMessages.NoConnection;
            }
        }

        private void ReturnsHistory_Click(object sender, RoutedEventArgs e)
        {
            if (_state.LocalOnly) { StatusText.Text = Delwaqty.Pos.Core.Returns.ReturnMessages.NotLinked; return; }
            new ReturnsWindow(_sync, _state.MerchantId, EnsureSession, _localDb.CashMovements,
                () => _currentShiftId, RefreshExpectedCash) { Owner = this }.ShowDialog();
        }

        // ==================== SYNC ====================

        private async System.Threading.Tasks.Task SyncNow()
        {
            if (_state.LocalOnly)
            {
                // Standalone buyer: the subscription and the clock still sync
                // (that is the account level), but there is no shop to push
                // orders or pull a catalog for until the account becomes a
                // merchant. Selling, printing and the local journal all work.
                if (Accounts != null) await Accounts.RefreshAsync();
                var localMode = ClockBlocked() ? PosMode.Locked : LicenseGuard.Evaluate(_state, DateTimeOffset.UtcNow);
                if (localMode != _mode) { _mode = localMode; ApplyMode(); }
                // Say it on every tick instead of leaving the last "آخر مزامنة" line
                // standing: this till is not linked, and nothing is being uploaded.
                SyncDetailText.Text = _state.ShopLinkError != null
                    ? "تعذر ربط الجهاز بمتجر الحساب — لا مزامنة ولا رفع: " + _state.ShopLinkError
                    : "الحساب مش مربوط بمتجر — البيع على الجهاز فقط، ولا رفع للمبيعات.";
                UpdateSyncBadge();
                return;
            }
            if (_syncing) return;
            _syncing = true;
            try
            {
                // #119 follow-up: the license clock is evaluated on every
                // sync tick BEFORE any network step — a failed session
                // refresh must never leave a stale mode past expiry/grace.
                // #1381: the anti-crack clock is live mid-session here too, not
                // only in the local-only branch. Try the online clock sync when
                // one is due (offline it just falls back to the local decision),
                // then let the clock close the till if the hard stop was hit —
                // the clock is the ONLY thing allowed to stop a sale (owner
                // rule, never connectivity).
                if (Accounts != null)
                {
                    var decision = Accounts.ClockDecision;
                    if (decision == null || decision.RequireOnlineSync || decision.Status == ClockStatus.SyncDue)
                        await Accounts.SyncNowAsync();
                }
                var clockMode = ClockBlocked() ? PosMode.Locked : LicenseGuard.Evaluate(_state, DateTimeOffset.UtcNow);
                if (clockMode != _mode) { _mode = clockMode; ApplyMode(); }

                if (_localDb.RepairState != null) { UpdateSyncBadge(); return; }
                if (!await EnsureSession()) { UpdateSyncBadge(); return; }

                // #119: periodic verified license refresh — a suspension or
                // expiry decided on the server reaches a running app within
                // the refresh interval, not only at the next restart. The
                // mode is re-evaluated after ANY outcome: refreshed, denied,
                // or skipped (null) — the clock moved regardless.
                var refreshed = await _licenseRefresher.RefreshAsync(_state, DateTimeOffset.UtcNow);
                var newMode = ClockBlocked()
                    ? PosMode.Locked
                    : refreshed != null
                        ? refreshed.Mode
                        : LicenseGuard.Evaluate(_state, DateTimeOffset.UtcNow);
                if (newMode != _mode)
                {
                    _mode = newMode;
                    ApplyMode();
                }

                var flush = await _engine.FlushAsync();
                SyncFailureReport.Append(_dataDir, flush.Failures, DateTimeOffset.UtcNow, _loggedFailures);
                if (flush.Rejected.Count > 0)
                {
                    // 856: the server refused these for good, so they are out of the
                    // retry queue and the owner is told in Arabic what to do. A sale
                    // void refused because the sale has a return also puts the sale
                    // back to completed on this till, so the screen matches the books.
                    SyncFailureReport.Append(_dataDir, flush.Rejected, DateTimeOffset.UtcNow, _loggedFailures);
                    foreach (var rej in flush.Rejected)
                    {
                        if (rej.Type == "sale_void")
                        {
                            var saleOp = PushRejection.SaleOpIdOf(_localDb.Outbox.PayloadOf(rej.OpId));
                            if (saleOp != null) _localDb.Sales.MarkUnvoided(saleOp);
                        }
                    }
                    RefreshShiftSales();
                    RefreshExpectedCash();
                    StatusText.Text = PushRejection.Arabic(flush.Rejected[0].Type, flush.Rejected[0].Reason) +
                        (flush.Rejected.Count > 1 ? " (وفي " + (flush.Rejected.Count - 1) + " عملية أخرى)" : "");
                }
                // The status line combines every message instead of letting
                // one overwrite the other, and the commission count is the
                // ACCUMULATED unacknowledged total, not this flush's count.
                var statusParts = new List<string>();
                if (flush.RepricedLines > 0 || flush.ClientPricedLines > 0)
                    statusParts.Add("السيرفر حدّث " + flush.RepricedLines + " سعراً؛ " +
                        flush.ClientPricedLines + " صنفاً بسعرك (قيد المراجعة)");
                foreach (var id in flush.CommissionMissingSaleIds)
                {
                    string opId = null;
                    flush.CommissionMissingOpIds.TryGetValue(id, out opId);
                    RecordMissingSale(id, opId);
                }
                if (_commissionMissingSales.Count > 0)
                    statusParts.Add("في " + _commissionMissingSales.Count +
                        " فاتورة اترفعت من غير عمولة مسجلة — راجعها مع الإدارة.");
                // #729 review: while a shift opening this till queued has not been
                // acknowledged, adoption of a server shift is refused and this shift's
                // sales wait. A till that waits and says nothing is a cashier staring at
                // a drawer that will not open, so the state goes on the status line.
                var stuckOpen = _localDb.Outbox.Pending(200)
                    .FirstOrDefault(o => o.Type == "shift_open" && o.Attempts > 0);
                if (stuckOpen != null)
                    statusParts.Add("فتح الوردية لم يوصل للخادم بعد (" + stuckOpen.Attempts +
                        " محاولة) — البيع مستمر، والرفع هيكمل أول ما يتأكد");
                if (statusParts.Count > 0)
                    StatusText.Text = string.Join("؛ ", statusParts);
                if (flush.AdjustedTotals.Count > 0)
                {
                    // The server approved different totals (discount clamped or
                    // lines repriced): the journal follows the server, and the
                    // cashier hears about it instead of finding it at close.
                    foreach (var pair in flush.AdjustedTotals) _localDb.Sales.UpdateTotal(pair.Key, pair.Value);
                    StatusText.Text = "السيرفر اعتمد إجمالياً مختلفاً لـ " + flush.AdjustedTotals.Count +
                        " فاتورة (الخصم اتقصّ للحد المسموح أو الأسعار اتعدلت) — راجع دفتر المبيعات.";
                    RefreshShiftSales();
                    RefreshExpectedCash();
                }

                // #117: adopt the server shift ids the flush resolved; remap
                // the local journal so shifts group by the server id.
                foreach (var pair in flush.ResolvedShifts)
                {
                    _localDb.Sales.RemapShift(pair.Key, pair.Value);
                    _localDb.CashMovements.RemapShift(pair.Key, pair.Value);
                    if (_currentShiftId == pair.Key)
                    {
                        _currentShiftId = pair.Value;
                        _serverShiftId = pair.Value;
                        SaveShiftState();
                        RefreshShiftUi();
                    }
                }

                var summary = await PullOnceAsync();
                ApplyPullUi(summary);
                SyncDetailText.Text = "آخر مزامنة: " + DateTime.Now.ToString("HH:mm:ss") +
                    " — أصناف: " + summary.Products + "، عملاء: " + summary.Customers +
                    (summary.Warning != null ? "\n⚠ " + summary.Warning : "") +
                    (summary.KeptLocalEdits.Count > 0
                        ? "\n⚠ تعديلات استيراد محفوظة على الجهاز ده ولسه ما اترفعتش للمنصة: " +
                          summary.KeptLocalEdits.Count + " صنف"
                        : "") +
                    (flush.Failures.Count > 0 ? "\nعمليات فشلت: " + flush.Failures.Count + "\n" +
                        SyncFailureReport.Summarize(flush.Failures, 3) : "") +
                    (flush.Blocked > 0 ? "\nعمليات تنتظر اكتمال المزامنة: " + flush.Blocked : "") +
                    (_localDb.Outbox.RejectedCount() > 0
                        ? "\nعمليات لم تُعَد المحاولة: " + _localDb.Outbox.RejectedCount() +
                          " — " + PushRejection.Arabic(
                              _localDb.Outbox.Rejected(1)[0].Type, _localDb.Outbox.Rejected(1)[0].Reason)
                        : "");
            }
            catch (PullApplier.PullFigureUnreadable ex)
            {
                // The server sent a figure this till cannot read. It refused the whole pull
                // rather than write a guess: a price written as 0.00 is a product the shop
                // gives away. The sentence names the row and the column, because a till that
                // stops syncing with no name in it is a dead end for the merchant.
                SyncDetailText.Text = ex.Message;
            }
            catch (Exception)
            {
                SyncDetailText.Text = "تعذرت المزامنة — سيُعاد تلقائياً. البيع يستمر بدون اتصال.";
            }
            finally
            {
                _syncing = false;
                UpdateSyncBadge();
            }
        }

        /// <summary>
        /// One pull, with the cursor the last successful one left (857). Returns the
        /// summary so the caller can put it on screen.
        /// </summary>
        /// <summary>1355: this shop's pharmacy-license verdict as this
        /// till last verified it. One source: the pharmacy_license object
        /// a pull carried. The store is the governing copy; the sealed
        /// activation stamp is the same verdict copied at the same pull,
        /// read only when the store holds no verdict for this shop (a
        /// fresh pos.db under a restored seal). Anything unreadable is
        /// no verdict: the gate fails closed and the server decides.</summary>
        private Delwaqty.Pos.Core.Licensing.PharmacyLicenseState PharmacyLicenseNow()
        {
            try
            {
                var s = _localDb.PharmacyLicense.Read(_state.MerchantId);
                if (s != null) return s;
                return Delwaqty.Pos.Core.Licensing.PharmacyLicenseStamp.FromState(_state);
            }
            catch
            {
                return null;
            }
        }

        /// <summary>1355: is this shop's pharmacy license proof currently
        /// approved, on the last verdict a pull carried? Anything unreadable
        /// is a no: the gate fails closed and the server decides for real.</summary>
        private bool PharmacyLicensedNow()
        {
            var s = PharmacyLicenseNow();
            return s != null && s.IsLicensed(DateTimeOffset.UtcNow);
        }

        private async System.Threading.Tasks.Task<PullApplier.Summary> PullOnceAsync()
        {
            await _pullGate.WaitAsync().ConfigureAwait(true);
            try
            {
                var cursor = _localDb.PullCursor.Read(_state.MerchantId);
                var ledgerAfter = _ledgerFromStart ? (long?)null : cursor.LedgerAfter;
                var productsSince = _productsFromStart ? null : cursor.ProductsSince;
                // This till's order value at the moment the request goes out: the server's
                // answer describes the shop as of this moment or later, never earlier. A
                // durable counter, not the clock: a backward step must not make this pull
                // look newer than a refusal recorded after it.
                var requestedSeq = _localDb.Outbox.NextSyncSeq();
                var pull = await _sync.Pull(_state.MerchantId, productsSince, cursor.CustomersSince, ledgerAfter);
                // A full pull only when this request carried no product cursor. With a
                // cursor the product list is a change set, so absence from it removes
                // nothing; a deletion arrives as a tombstone instead (857).
                var summary = PullApplier.Apply(pull, _products, _productsFromStart || cursor.IsEmpty);
                summary.RequestedSeq = requestedSeq;
                // The cursor moves ONLY on ok:true. A pull that failed, or that came back
                // without an ok, leaves the old cursor in place, so the next poll asks for
                // the same window again instead of skipping what it never applied.
                if (summary.Ok && summary.Cursor != null)
                {
                    _localDb.PullCursor.Save(_state.MerchantId, summary.Cursor);
                    _ledgerFromStart = false;
                    _productsFromStart = false;
                }
                // 1355: the license verdict moves only on ok:true too. A pull
                // that failed leaves the previous verdict to age out.
                if (summary.Ok && summary.PharmacyLicense != null)
                {
                    _localDb.PharmacyLicense.Save(_state.MerchantId, summary.PharmacyLicense);
                    // The same verdict stamps the sealed activation state,
                    // so the activation record carries the license evidence
                    // this till verified. A reseal that fails leaves the
                    // store verdict governing; it must not fail the pull.
                    Delwaqty.Pos.Core.Licensing.PharmacyLicenseStamp.StampInto(
                        _state, summary.PharmacyLicense);
                    try { _activation.Reseal(_state); } catch { }
                }
                return summary;
            }
            finally
            {
                _pullGate.Release();
            }
        }

        /// <summary>
        /// True while a close of this shift is still queued: the server has not received it
        /// yet, so it still reports the shift as open, and adopting it back would put the
        /// next sale on a shift the cashier has already closed.
        /// </summary>
        /// <summary>
        /// Whether the server's open shift may become this till's shift. The rule lives
        /// in Core (ShiftAdoption) so it can be tested there: a shift this device has
        /// ever queued a close for is closed, whether that close is still waiting or the
        /// server already acknowledged it. The old check here compared the op type with
        /// "daily_close", the till queues "rpc:daily_close", and it never fired at all.
        /// A store that cannot be read refuses the adoption rather than allowing it: a
        /// shift wrongly reopened costs money, a shift not adopted costs one tap.
        /// </summary>
        private bool ShouldAdoptServerShift(string serverOpenShiftId, long pullRequestedSeq)
        {
            try
            {
                return ShiftAdoption.ShouldAdopt(serverOpenShiftId, _currentShiftId,
                    _localDb.Outbox, pullRequestedSeq);
            }
            catch (Exception)
            {
                return false;
            }
        }

        /// <summary>What a pull changes on screen, whether it came from the sync tick
        /// or from the 15-second poll.</summary>
        private void ApplyPullUi(PullApplier.Summary summary)
        {
            if (summary == null) return;
            if (summary.Removed.Count > 0)
                SyncFailureReport.AppendNote(_dataDir, "removed " + summary.Removed.Count +
                    " not sold anymore: " + string.Join("; ", summary.Removed), DateTimeOffset.UtcNow);
            if (summary.Tombstoned.Count > 0)
                SyncFailureReport.AppendNote(_dataDir, "deleted on the server, dropped here: " +
                    summary.Tombstoned.Count, DateTimeOffset.UtcNow);
            if (summary.Warning != null)
                SyncFailureReport.AppendNote(_dataDir, "empty product list, nothing removed", DateTimeOffset.UtcNow);
            _customers = summary.CustomerList;
            CustomersGrid.ItemsSource = _customers;
            if (ShouldAdoptServerShift(summary.OpenShiftId, summary.RequestedSeq))
            {
                // A shift opened on another device, or one this till closed and the server
                // refused to close: adopt it locally.
                _currentShiftId = summary.OpenShiftId;
                _serverShiftId = summary.OpenShiftId;
                // The float comes back with it. Closing a shift clears this till's float
                // because the close carried it, so an adoption that restored only the ids
                // would reconcile the drawer against zero - a false short by the float on
                // the expected-cash line - and the next close would go out saying the
                // drawer started empty. The server holds the figure in open_shift.
                _currentFloat = summary.OpenShiftFloat ?? 0m;
                SaveShiftState();
                RefreshShiftUi();
            }
        }

        /// <summary>
        /// 857: the 15-second poll. Pull only - no push, no license refresh, no clock
        /// work, because those belong to the 60-second sync tick. A failure here stays
        /// quiet and is reported by that tick: a till that flashed an error every 15
        /// seconds while the internet was down would be worse than one that waits.
        /// </summary>
        private async System.Threading.Tasks.Task PullTickAsync()
        {
            if (_pulling || _state.LocalOnly || _localDb.RepairState != null) return;
            _pulling = true;
            try
            {
                if (!await EnsureSession()) return;
                ApplyPullUi(await PullOnceAsync());
            }
            catch (Exception)
            {
                // The 60-second tick reports it. Selling continues either way.
            }
            finally
            {
                _pulling = false;
            }
        }

        private async System.Threading.Tasks.Task<bool> EnsureSession()
        {
            // Account-first installs (624): the signed-in account is the ONE
            // token source. Reading the legacy sealed token here instead left
            // the till's sync client with no token at all, so the outbox never
            // flushed, the catalog never pulled and sales queued forever.
            if (Accounts != null)
            {
                var account = Accounts.Session;
                if (account != null && !account.IsExpired(DateTimeOffset.UtcNow))
                {
                    _sync.AccessToken = account.AccessToken;
                    ReloginButton.Visibility = Visibility.Collapsed;
                    return true;
                }
                if (await Accounts.RefreshSessionAsync() && Accounts.Session != null)
                {
                    _sync.AccessToken = Accounts.Session.AccessToken;
                    ReloginButton.Visibility = Visibility.Collapsed;
                    return true;
                }
                _sync.AccessToken = null;
                ReloginButton.Visibility = Visibility.Visible;
                StatusText.Text = "انتهت الجلسة — البيع يستمر، والرفع ينتظر تسجيل الدخول من جديد";
                return false;
            }
            if (_session != null && !_session.IsExpired(DateTimeOffset.UtcNow))
            {
                _sync.AccessToken = _session.AccessToken;
                ReloginButton.Visibility = Visibility.Collapsed;
                return true;
            }
            string refresh, email;
            if (!_activation.TryLoadRefreshToken(out refresh, out email)) return false;
            try
            {
                _session = await _auth.Refresh(refresh);
                _activation.SaveRefreshToken(_session.RefreshToken, _session.Email ?? email);
                _sync.AccessToken = _session.AccessToken;
                ReloginButton.Visibility = Visibility.Collapsed;
                return true;
            }
            catch
            {
                _session = null;
                ReloginButton.Visibility = Visibility.Visible;
                StatusText.Text = "انتهت الجلسة — البيع يستمر، والرفع ينتظر تسجيل الدخول مرة أخرى";
                return false;
            }
        }

        private bool _badgeHooked;

        /// <summary>Unacknowledged commission-less sales: server sale id +
        /// the local op id whose journal row it is (null when the entry came
        /// from the top-level list only). Kept in memory AND in
        /// PosLocalDb.CommissionMissing, cleared only on acknowledgement.</summary>
        private List<KeyValuePair<string, string>> _commissionMissingSales = new List<KeyValuePair<string, string>>();

        /// <summary>Remember one commission-less sale, in memory and on disk,
        /// once. Fills in the local op id when a later flush knows it.</summary>
        private void RecordMissingSale(string saleId, string opId)
        {
            var existing = _commissionMissingSales.FindIndex(m => m.Key == saleId);
            if (existing < 0)
            {
                _commissionMissingSales.Add(new KeyValuePair<string, string>(saleId, opId));
                _localDb.CommissionMissing.Record(saleId, opId);
            }
            else if (opId != null && _commissionMissingSales[existing].Value == null)
            {
                _commissionMissingSales[existing] = new KeyValuePair<string, string>(saleId, opId);
                _localDb.CommissionMissing.Record(saleId, opId);
            }
        }

        /// <summary>The reference the cashier matches against the journal's
        /// "المرجع" column (first 8 of the local op id). A top-level-only
        /// entry has no local id — fall back to the server sale id.</summary>
        private static string MissingRef(KeyValuePair<string, string> m)
        {
            var id = string.IsNullOrEmpty(m.Value) ? m.Key : m.Value;
            return id.Substring(0, Math.Min(8, id.Length));
        }

        // ==================== CASH DRAWER ====================

        // The drawer hangs off the receipt printer's RJ11 port. It is OFF unless the
        // shop switches it on and names its printer: a till that opens the drawer by
        // itself in a shop that never asked for it is worse than one that never does.
        // A failure is a yellow line, never a dialog: the sale is already recorded and
        // nothing at the till may wait on the drawer.
        // Runs AFTER the receipt has been shown, and off the dispatcher: the spooler
        // calls block, and a print queue that hangs must never hold the till or delay
        // the paper the customer is waiting for.
        private async void PulseDrawerAfterSale()
        {
            var settings = _drawer;
            if (settings == null || !settings.Enabled) return;
            string error;
            try
            {
                error = await System.Threading.Tasks.Task.Run(() => Drawer.TryPulse(settings));
            }
            catch (Exception ex)
            {
                error = ex.Message;
            }
            // Every enabled attempt is in the log, success included: the drawer is
            // cash access, and a shop asking "did it open?" deserves a record.
            Delwaqty.Pos.Core.Drawer.DrawerLog.Append(_dataDir, DateTimeOffset.Now, "sale", null, error);
            if (error == null) HideDrawerWarning();
            else ShowDrawerWarning(error);
        }

        private void ShowDrawerWarning(string text)
        {
            DrawerWarningText.Text = text;
            DrawerWarningBar.Visibility = Visibility.Visible;
        }

        private void HideDrawerWarning()
        {
            DrawerWarningBar.Visibility = Visibility.Collapsed;
        }

        // STAFF ARE NOT WIRED INTO THE TILL YET (the staff sign-in / switch-staff UI and
        // the device-registered sale path are not shipped). Every drawer action here -
        // the settings, the manual open - therefore runs under the owner session and is
        // owner-only by construction, not by a check. That is a gap, not a permissions
        // design: before staff can sign in at the till, a can_open_drawer permission must
        // exist end to end (staff row, device, permission flag) and gate both the manual
        // open and the automatic kick. Do NOT "fix" this by opening it to a staff role.
        /// <summary>
        /// A manual open with no sale behind it. Cash-drawer access without a sale is
        /// exactly what a shop needs a trace of, so a reason is required and the line
        /// is written before the pulse is sent.
        /// </summary>
        private void OpenDrawerNoSale_Click(object sender, RoutedEventArgs e)
        {
            if (_drawer == null || !_drawer.Enabled)
            {
                StatusText.Text = "فتح الدرج من الشاشة غير مفعّل. فعّله من إعدادات الدرج في تبويب المزامنة والإعدادات.";
                return;
            }
            var reason = InputDialog.Ask(this, "فتح الدرج بدون بيع", "سبب فتح الدرج (مطلوب):", "");
            if (reason == null) return;
            reason = reason.Trim();
            if (reason.Length == 0)
            {
                StatusText.Text = "لم يُفتح الدرج: لازم تكتب سبب الفتح.";
                return;
            }
            // The reason goes down BEFORE the pulse: if the send blocks or the process
            // dies, the record that the drawer was opened by hand still exists.
            Delwaqty.Pos.Core.Drawer.DrawerLog.Append(_dataDir, DateTimeOffset.Now, "no_sale", reason, null);
            var error = Drawer.TryPulse(_drawer);
            if (error != null)
                Delwaqty.Pos.Core.Drawer.DrawerLog.Append(_dataDir, DateTimeOffset.Now, "no_sale", reason, error);
            if (error != null) { ShowDrawerWarning(error); return; }
            HideDrawerWarning();
            StatusText.Text = "فُتح الدرج بدون بيع — السبب: " + reason;
        }

        private void LoadDrawerSettingsIntoUi()
        {
            if (_drawer == null) return;
            DrawerEnabledCheck.IsChecked = _drawer.Enabled;
            DrawerPrinterBox.Text = _drawer.PrinterName ?? "";
            DrawerPinCombo.SelectedIndex = _drawer.Pin == Delwaqty.Pos.Core.Drawer.DrawerPulse.Pin5 ? 1 : 0;
            DrawerStatusText.Text = _drawer.Ready
                ? "الدرج مفعّل على: " + _drawer.PrinterName + " (" + Delwaqty.Pos.Core.Drawer.DrawerPulse.Describe(_drawer.Pin) + ")"
                : "الدرج متوقف.";
        }

        private void SaveDrawer_Click(object sender, RoutedEventArgs e)
        {
            var name = (DrawerPrinterBox.Text ?? "").Trim();
            var enabled = DrawerEnabledCheck.IsChecked == true;
            if (enabled && name.Length == 0)
            {
                DrawerStatusText.Text = "اكتب اسم الطابعة الأول: الدرج بيتوصل على كابل طابعة الإيصالات.";
                return;
            }
            var s = new Delwaqty.Pos.Core.Drawer.DrawerSettings
            {
                Enabled = enabled,
                PrinterName = name,
                Pin = DrawerPinCombo.SelectedIndex == 1
                    ? Delwaqty.Pos.Core.Drawer.DrawerPulse.Pin5
                    : Delwaqty.Pos.Core.Drawer.DrawerPulse.Pin2,
            };
            try
            {
                s.Save(_dataDir);
                _drawer = s;
                LoadDrawerSettingsIntoUi();
                if (!enabled) HideDrawerWarning();
                StatusText.Text = enabled ? "حُفظ إعداد الدرج: يفتح مع كل بيع." : "حُفظ إعداد الدرج: متوقف.";
            }
            catch (Exception ex)
            {
                DrawerStatusText.Text = "تعذر حفظ الإعداد: " + ex.Message;
            }
        }

        private void UpdateSyncBadge()
        {
            var pending = _localDb.Outbox.PendingCount();
            if (_state != null && _state.LocalOnly)
            {
                // A till that cannot upload must never report "nothing pending":
                // that check mark is the one thing a shop reads as "we are synced".
                SyncBadge.Text = pending == 0
                    ? "غير مربوط بمتجر — لا رفع"
                    : "غير مربوط بمتجر — " + pending + " عملية على الجهاز";
            }
            else
            {
                SyncBadge.Text = pending == 0 ? "لا عمليات معلقة ✅" : "معلق: " + pending + " عملية";
            }
            // A transfer picture the till could not send must not vanish quietly (670).
            var lostProofs = _localDb.Outbox.PaymentMeta.UnuploadedProofCount();
            if (lostProofs > 0) SyncBadge.Text += " · إثبات غير مرفوع: " + lostProofs;
            if (_commissionMissingSales.Count > 0) SyncBadge.Text += " · عمولة ناقصة: " + _commissionMissingSales.Count;
            // 856: an op the server answered for good is not "pending" — it will never
            // upload — so it gets its own count instead of vanishing from the badge. The
            // label does not say "refused": one of these may be a close that landed.
            var rejected = _localDb.Outbox.RejectedCount();
            if (rejected > 0) SyncBadge.Text += " · تحتاج مراجعة: " + rejected;
            if (!_badgeHooked)
            {
                _badgeHooked = true;
                SyncBadge.MouseLeftButtonUp += (s, e) =>
                {
                    if (_localDb.Outbox.PaymentMeta.UnuploadedProofCount() > 0)
                    {
                        if (MessageBox.Show(this, "إثباتات تحويل لم تُرفع (الصورة أو رقم العملية). البيع لم يتأثر. إخفاء هذا التنبيه؟",
                                "الإثبات", MessageBoxButton.YesNo, MessageBoxImage.Information) == MessageBoxResult.Yes)
                        {
                            _localDb.Outbox.PaymentMeta.AcknowledgeProofFailures();
                            UpdateSyncBadge();
                        }
                        // No return: the commission dialog below must still
                        // show — it was unreachable while proofs were pending.
                    }
                    if (_commissionMissingSales.Count > 0)
                    {
                        // The journal's "المرجع" column shows the local op id,
                        // so the dialog lists that (first 10 + overflow count:
                        // a plain MessageBox has no scroll).
                        var shown = _commissionMissingSales.Take(10).ToList();
                        var refs = string.Join("\n", shown.Select(m => MissingRef(m)).ToArray());
                        var text = "فاتورات اترفعت من غير عمولة مسجلة (مفيش قاعدة عمولة سارية):\n" + refs;
                        if (_commissionMissingSales.Count > 10)
                            text += "\nو " + (_commissionMissingSales.Count - 10) + " فاتورة أخرى.";
                        text += "\n\nالبيع نفسه سليم — العمولة بس اللي محتاجة تتسجل يدوياً من الإدارة. إخفاء هذا التنبيه؟";
                        if (MessageBox.Show(this, text,
                                "عمولة ناقصة", MessageBoxButton.YesNo, MessageBoxImage.Information) == MessageBoxResult.Yes)
                        {
                            _commissionMissingSales.Clear();
                            _localDb.CommissionMissing.Clear();
                            UpdateSyncBadge();
                        }
                    }
                };
            }
            // A held commission alert is never "all clear": gold outranks the
            // pending-ops orange, and green means nothing is outstanding.
            SyncBadge.Foreground = _commissionMissingSales.Count > 0
                ? System.Windows.Media.Brushes.Gold
                : pending == 0
                    ? System.Windows.Media.Brushes.LightGreen
                    : System.Windows.Media.Brushes.Orange;
            RefreshStatusStrip();
        }

        /// <summary>
        /// The 42px strip under the top bar (approved mockup, Dec 3 2026). It is
        /// collapsed unless there is something to say, and it decides nothing:
        /// StatusStrip.Decide owns the states, their priority and their words.
        /// The numbers are the ones the app already has - the subscription date,
        /// the trusted clock's last sync, and the server's own windows.
        /// </summary>
        private void RefreshStatusStrip()
        {
            // No account (the tour window): there is no licence, no clock and
            // nothing to say - an empty strip would just look broken (#1392).
            if (Accounts == null)
            {
                StatusStripBar.Visibility = Visibility.Collapsed;
                _stripKind = StripKind.None;
                return;
            }

            var decision = Accounts.ClockDecision;
            var catalog = Accounts.Catalog;
            var daysLeft = StatusStrip.DaysLeft(_state.ExpiresAt, DateTimeOffset.UtcNow);

            var strip = StatusStrip.Decide(
                decision != null && !decision.AllowUse,
                decision != null ? decision.Reason : null,
                // The licence alone, so a stopped licence with no date to count
                // down still explains itself on the strip (#1393).
                LicenseGuard.Evaluate(_state, DateTimeOffset.UtcNow) == PosMode.Locked,
                _state.Status,
                decision != null ? decision.SinceSync : (TimeSpan?)null,
                daysLeft,
                catalog != null ? catalog.RenewBannerDays : 7,
                catalog != null ? catalog.SyncEveryDays : 3,
                catalog != null ? catalog.OfflineHardStopDays : 5);

            _stripKind = strip.Kind;
            if (!strip.IsVisible)
            {
                StatusStripBar.Visibility = Visibility.Collapsed;
                return;
            }

            StatusStripBar.Background = new SolidColorBrush(
                (Color)ColorConverter.ConvertFromString(StatusStrip.Colour(strip.Kind)));
            var ink = new SolidColorBrush((Color)ColorConverter.ConvertFromString(StatusStrip.Ink));
            StripLineText.Foreground = ink;
            StripMetaText.Foreground = ink;
            StripIconText.Text = strip.Icon;
            StripLineText.Text = strip.Text;
            StripMetaText.Text = strip.Meta ?? "";
            StripActionButton.Content = strip.Action ?? "";
            StripActionButton.Visibility = strip.Action == null ? Visibility.Collapsed : Visibility.Visible;
            StatusStripBar.Visibility = Visibility.Visible;
        }

        private async void StripAction_Click(object sender, RoutedEventArgs e)
        {
            if (_stripKind == StripKind.Renewal || _stripKind == StripKind.LicenceStopped)
            {
                if (Accounts == null) return;
                new SubscriptionStatusWindow(Accounts) { Owner = this }.ShowDialog();
                await RefreshLicenceAsync();
                RefreshStatusStrip();
                return;
            }
            await SyncNow();
            RefreshStatusStrip();
        }

        private void UpdateLicenseBadge()
        {
            if (_mode == PosMode.Locked)
            {
                LicenseBadge.Text = _state.Status == "suspended" ? "موقوف ⛔" : "منتهي ⛔";
                return;
            }
            var planAr = _state.Plan == "trial" ? "تجريبي" : "مفعل";
            if (_state.ExpiresAt.HasValue)
            {
                var days = (int)(_state.ExpiresAt.Value - DateTimeOffset.UtcNow).TotalDays;
                planAr += days >= 0 ? " (" + days + " يوم)" : " (منتهي - فترة سماح)";
            }
            LicenseBadge.Text = planAr;
        }

        private async void Relogin_Click(object sender, RoutedEventArgs e)
        {
            if (Accounts != null)
            {
                // Account installs sign in through the account screen, never
                // through the legacy key dialog.
                var auth = new AuthWindow(Accounts) { Owner = this };
                if (auth.ShowDialog() == true && Accounts.SignedIn)
                {
                    _sync.AccessToken = Accounts.Session.AccessToken;
                    ReloginButton.Visibility = Visibility.Collapsed;
                    await SyncNow();
                }
                return;
            }
            string refresh, email;
            _activation.TryLoadRefreshToken(out refresh, out email);
            var dlg = new SignInAgainDialog(_auth, email) { Owner = this };
            if (dlg.ShowDialog() == true && dlg.Session != null)
            {
                _session = dlg.Session;
                _activation.SaveRefreshToken(_session.RefreshToken, _session.Email ?? email);
                _sync.AccessToken = _session.AccessToken;
                ReloginButton.Visibility = Visibility.Collapsed;
                await SyncNow();
            }
        }

        private void CheckUpdate_Click(object sender, RoutedEventArgs e)
        {
            new UpdateDialog(_ota) { Owner = this }.ShowDialog();
        }

        /// <summary>
        /// OTA check at launch. A new build shows a NON-BLOCKING banner: the
        /// cashier keeps selling while the update waits, and the download,
        /// the hash check and the install handoff start only when the user
        /// presses the update button.
        /// </summary>
        private async System.Threading.Tasks.Task OfferUpdateIfAvailable()
        {
            try
            {
                var result = await _ota.CheckForUpdateAsync(PosConfig.OtaBuildNumber);
                if (result == null || !result.NeedsUpdate || result.Channel == null) return;
                UpdateBannerText.Text = "يوجد تحديث جديد (الإصدار " + result.Channel.VersionName + ") - حدّث الآن";
                UpdateBanner.Visibility = Visibility.Visible;
            }
            catch { /* never break launch on an update check */ }
        }

        private void UpdateBanner_Click(object sender, RoutedEventArgs e)
        {
            UpdateBanner.Visibility = Visibility.Collapsed;
            try
            {
                new UpdateDialog(_ota) { Owner = this }.ShowDialog();
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, "تعذر بدء التحديث: " + ex.Message, "التحديث",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }

        private void UpdateBannerDismiss_Click(object sender, RoutedEventArgs e)
        {
            UpdateBanner.Visibility = Visibility.Collapsed;
        }

        private async void SyncNow_Click(object sender, RoutedEventArgs e)
        {
            await SyncNow();
        }

        /// <summary>
        /// Owner only: choose what heads the receipt (Delwaqty logo, own logo, shop name
        /// only). Saved on the server, then the cached profile is refreshed so the next
        /// receipt prints it. A failure changes nothing and never touches selling.
        /// </summary>
        private async void ReceiptHeader_Click(object sender, RoutedEventArgs e)
        {
            if (_staffSwitch != null && _staffSwitch.CurrentStaff != null)
            {
                MessageBox.Show(this, "تغيير رأس الإيصال للمالك فقط.", "الإيصال",
                    MessageBoxButton.OK, MessageBoxImage.Information);
                return;
            }
            var profile = Delwaqty.Pos.Core.Sales.ReceiptProfile.Load(_dataDir);
            var dlg = new ReceiptLogoModeDialog(profile == null ? null : profile.LogoMode,
                System.IO.File.Exists(Delwaqty.Pos.Core.Sales.ReceiptAssets.LogoPath(_dataDir)))
            { Owner = this };
            if (dlg.ShowDialog() != true) return;
            try
            {
                if (!await EnsureSession()) { UpdateSyncBadge(); return; }
                var answer = await _sync.SetReceiptLogoMode(_state.MerchantId, dlg.Mode);
                if (!ReceiptLogoModeAccepted(answer))
                {
                    MessageBox.Show(this, "تعذر حفظ رأس الإيصال الآن. حاول مرة أخرى عند الاتصال.", "الإيصال",
                        MessageBoxButton.OK, MessageBoxImage.Warning);
                    return;
                }
                if (Accounts != null) await Accounts.RefreshReceiptProfileAsync(_state.MerchantId, _dataDir);
                StatusText.Text = "تم حفظ رأس الإيصال";
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, "تعذر حفظ رأس الإيصال: " + ex.Message, "الإيصال",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }

        /// <summary>The server's answer is JSON (spacing varies): accepted only when ok is true.</summary>
        private static bool ReceiptLogoModeAccepted(string json)
        {
            try
            {
                using (var doc = System.Text.Json.JsonDocument.Parse(json ?? "{}"))
                {
                    System.Text.Json.JsonElement ok;
                    return doc.RootElement.TryGetProperty("ok", out ok) &&
                           ok.ValueKind == System.Text.Json.JsonValueKind.True;
                }
            }
            catch { return false; }
        }

        private void SignOut_Click(object sender, RoutedEventArgs e)
        {
            if (MessageBox.Show(this,
                    "سيُطلب التفعيل مرة أخرى عند التشغيل القادم. المبيعات المحلية تبقى. متابعة؟",
                    "تسجيل الخروج", MessageBoxButton.YesNo, MessageBoxImage.Question) != MessageBoxResult.Yes)
                return;
            _activation.Deactivate();
            MessageBox.Show(this, "سُجل الخروج. أعد تشغيل البرنامج للتفعيل.", "تم",
                MessageBoxButton.OK, MessageBoxImage.Information);
            Application.Current.Shutdown();
        }
    }

    /// <summary>One shared HttpClient (socket reuse) for the app lifetime.</summary>
    internal sealed class HttpClientFactory
    {
        public readonly System.Net.Http.HttpClient Client = new System.Net.Http.HttpClient
        {
            Timeout = TimeSpan.FromSeconds(30),
        };
    }
}
