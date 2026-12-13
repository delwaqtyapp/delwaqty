#if SCREENSHOT_TOUR
// CI screenshot instrumentation - compiled ONLY into the dedicated tour
// build (pos-windows.yml passes -p:DefineConstants to a separate output dir).
// The shipped cashier ZIP/installers are built without the symbol and a
// workflow step scans them to prove no tour marker survives.
//
// What this does, in a fully isolated synthetic scope (temp root, no
// activation, no seal, no production data - review #201):
//   1. Seeds a sample grocery dataset through the REAL data paths
//      (RetailCatalogCache.Upsert, PullApplier.Apply, PosLocalDb.CommitSale)
//      so screens show real content: 4 products, 1 customer with a debt,
//      1 completed sale.
//   2. Walks a fixed list of steps (5 tabs + payment, add-product and
//      receipt dialogs). Each step writes a one-shot ready-<slug> marker and
//      waits for the runner's ack-<slug> before advancing - capture and app
//      are synchronized, never timer-raced (review #202).
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;

namespace Delwaqty.Pos.Wpf
{
    public partial class MainWindow
    {
        private static readonly (string Slug, int? TabIndex, string Dialog)[] TourSteps =
        {
            ("tab-sales", 0, null),
            ("tab-inventory", 1, null),
            ("tab-customers", 2, null),
            ("tab-shifts", 3, null),
            ("tab-settings", 4, null),
            ("dialog-payment", null, "payment"),
            ("dialog-addproduct", null, "addproduct"),
            ("dialog-receipt", null, "receipt"),
            // 670: the post-sale transfer proof. dialog-attachproof opens on a
            // sale that has a transfer payment; sale-attachproof-refused opens
            // the same handler on a cash-only sale and captures the refusal,
            // because a capture set with only happy paths has not shown the
            // rule working.
            ("dialog-attachproof", null, "attachproof"),
            ("sale-attachproof-refused", null, "attachproof-refused"),
            ("screen-auth", null, "auth"),
            ("screen-signup", null, "signup"),
            ("screen-buy", null, "buy"),
            ("screen-subscription", null, "subscription"),
            ("screen-owner", null, "owner"),
        };

        private string _tourDir;
        private int _tourStep;
        private bool _tourWaitingAck;
        private Window _tourDialog;
        private string _tourProofOverride;

        // Started from the window's Loaded event (wired in MainWindow.xaml.cs),
        // after every field, control and dataset is initialized - never from
        // the constructor (reviewer order-of-init blocker).
        private void OnScreenshotTourLoaded(object sender, RoutedEventArgs e)
        {
            Loaded -= OnScreenshotTourLoaded;
            StartScreenshotTour();
        }

        internal void StartScreenshotTour()
        {
            _tourDir = Environment.GetEnvironmentVariable("DELWAQTY_TOUR_DIR")
                ?? Path.Combine(Path.GetTempPath(), "delwaqty-tour-markers");
            Directory.CreateDirectory(_tourDir);
            SeedTourDataset();
            var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(400) };
            timer.Tick += (s2, e2) => TourTick();
            timer.Start();
        }

        private void SeedTourDataset()
        {
            // A small grocery: four products on the shelf.
            _products.Upsert(new RetailProduct { Id = "tour-rice", Name = "Rice 1kg", NameAr = "أرز مصري ١ كجم", Price = 45m, Stock = 40m, Barcode = "6221000001", SearchNorm = "rice ارز", UpdatedAt = "2026-11-24T08:00:00Z" });
            _products.Upsert(new RetailProduct { Id = "tour-oil", Name = "Sunflower oil 700ml", NameAr = "زيت عباد الشمس ٧٠٠ مل", Price = 68m, Stock = 24m, Barcode = "6221000002", SearchNorm = "oil زيت", UpdatedAt = "2026-11-24T08:00:00Z" });
            _products.Upsert(new RetailProduct { Id = "tour-sugar", Name = "Sugar 1kg", NameAr = "سكر ١ كجم", Price = 30m, Stock = 55m, Barcode = "6221000003", SearchNorm = "sugar سكر", UpdatedAt = "2026-11-24T08:00:00Z" });
            _products.Upsert(new RetailProduct { Id = "tour-tea", Name = "Tea 100 bags", NameAr = "شاي ١٠٠ فتلة", Price = 55m, Stock = 18m, Barcode = "6221000004", SearchNorm = "tea شاي", UpdatedAt = "2026-11-24T08:00:00Z" });

            // One customer carrying a debt, through the real pull-apply path.
            var summary = PullApplier.Apply(
                "{\"server_time\":\"2026-11-24T08:00:00Z\",\"customers\":[" +
                "{\"id\":\"tour-c1\",\"name\":\"أم محمد\",\"phone\":\"01012345678\",\"balance\":120.50}]}",
                _products);
            _customers = summary.CustomerList;
            CustomersGrid.ItemsSource = _customers;

            // One completed cash sale in today's journal (2 rice + 1 oil).
            var sale = new SaleBuilder
            {
                ShiftId = "tour-shift-1",
                CustomerId = "tour-c1",
                CustomerName = "أم محمد",
            };
            sale.AddLine(new SaleLine { ProductId = "tour-rice", Name = "أرز مصري ١ كجم", Qty = 2, UnitPrice = 45m });
            sale.AddLine(new SaleLine { ProductId = "tour-oil", Name = "زيت عباد الشمس ٧٠٠ مل", Qty = 1, UnitPrice = 68m });
            sale.AddPayment("cash", 158m);
            sale.Close();
            _localDb.CommitSale(OutboxPayloads.Sale(sale), sale, "tour-shift-1");

            // A second completed sale paid by InstaPay, with a reference already
            // on record. The attach-proof capture needs a transfer payment to
            // attach to: opened on the cash-only sale above, the dialog would
            // not open at all and the capture would show the refusal instead of
            // the flow.
            var transferSale = new SaleBuilder
            {
                ShiftId = "tour-shift-1",
                CustomerName = "عميل تحويل",
            };
            transferSale.AddLine(new SaleLine { ProductId = "tour-sugar", Name = "سكر ١ كجم", Qty = 1, UnitPrice = 30m });
            transferSale.AddLine(new SaleLine { ProductId = "tour-tea", Name = "شاي ١٠٠ فتلة", Qty = 1, UnitPrice = 55m });
            transferSale.AddPayment("instapay", 85m);
            var transferProblem = transferSale.AttachTransfer("instapay", "900123456789", null);
            if (transferProblem != null) throw new InvalidOperationException("tour: instapay fixture refused: " + transferProblem);
            transferSale.Close();
            _localDb.CommitSale(OutboxPayloads.Sale(transferSale), transferSale, "tour-shift-1");
            RefreshShiftSales();

            // A filled cart on the selling tab: the screenshot must show
            // name/qty/price/total per row, not totals alone (defect 2 —
            // the columns bind to SaleLine properties, and an empty-cart
            // tour could never prove it).
            var cartSugar = new SaleLine { ProductId = "tour-sugar", Name = "سكر ١ كجم", Qty = 2, UnitPrice = 30m };
            var cartTea = new SaleLine { ProductId = "tour-tea", Name = "شاي ١٠٠ فتلة", Qty = 1, UnitPrice = 55m };
            _sale.AddLine(cartSugar);
            _cart.Add(cartSugar);
            _sale.AddLine(cartTea);
            _cart.Add(cartTea);
            RefreshTotal();
        }

        private void TourTick()
        {
            if (_tourWaitingAck)
            {
                if (!File.Exists(Path.Combine(_tourDir, "ack-" + TourSteps[_tourStep].Slug))) return;
                _tourDialog?.Close();
                _tourDialog = null;
                _tourStep++;
                _tourWaitingAck = false;
                if (_tourStep >= TourSteps.Length)
                {
                    File.WriteAllText(Path.Combine(_tourDir, "tour-done"), "done");
                }
                return;
            }
            if (_tourStep >= TourSteps.Length) return;

            var (slug, tabIndex, dialog) = TourSteps[_tourStep];
            string proof;
            if (tabIndex.HasValue)
            {
                Tabs.SelectedIndex = tabIndex.Value;
                // The product grids are search-driven by design (queries under
                // two chars return nothing): type a query so the seeded
                // products are visible in the capture. The catalog matches
                // only barcode + search_norm, so the queries must hit the
                // seeded norms (rice/oil/sugar/tea + Arabic), never NameAr
                // (#205). Each query is asserted non-empty before the ready
                // marker is written - an empty grid fails the tour loudly.
                if (tabIndex.Value == 0)
                {
                    SearchBox.Text = "أرز";
                    AssertSearchRows(SearchResults, "sales");
                }
                else if (tabIndex.Value == 1)
                {
                    StockSearchBox.Text = "سكر";
                    AssertSearchRows(StockResults, "inventory");
                }
                proof = "tab selected: " + ((TabItem)Tabs.Items[tabIndex.Value]).Header;
            }
            else
            {
                _tourDialog = OpenTourDialog(dialog);
                proof = _tourProofOverride ?? ("dialog open: " + dialog);
                _tourProofOverride = null;
            }
            File.WriteAllText(Path.Combine(_tourDir, "ready-" + slug), proof);
            _tourWaitingAck = true;
        }

        /// <summary>The seeded sale that has, or does not have, a transfer payment.</summary>
        private ShiftSaleRow TourSaleRow(bool withTransferPayment)
        {
            foreach (var item in ShiftSalesGrid.Items)
            {
                var row = item as ShiftSaleRow;
                if (row == null) continue;
                var hasTransfer = _localDb.Sales.SalePayments(row.OpId)
                    .Any(p => p.Method == "instapay" || p.Method == "vodafone_cash");
                if (hasTransfer == withTransferPayment) return row;
            }
            throw new InvalidOperationException(
                "tour: no seeded sale with a transfer payment = " + withTransferPayment + " in the shift grid");
        }

        private static void AssertSearchRows(System.Windows.Controls.ItemsControl grid, string name)
        {
            var items = grid.ItemsSource as System.Collections.ICollection;
            if (items == null || items.Count == 0)
                throw new InvalidOperationException("tour: " + name + " search returned no rows");
        }

        private Window OpenTourDialog(string dialog)
        {
            Window w;
            if (dialog == "payment")
            {
                var paySale = new SaleBuilder();
                paySale.AddLine(new SaleLine { ProductId = "tour-sugar", Name = "سكر ١ كجم", Qty = 1, UnitPrice = 30m });
                paySale.AddLine(new SaleLine { ProductId = "tour-tea", Name = "شاي ١٠٠ فتلة", Qty = 1, UnitPrice = 55m });
                w = new PaymentDialog(paySale, () => _customers) { Owner = this };
            }
            else if (dialog == "addproduct")
            {
                var tourCreator = new ProductCreator(_sync, _state.MerchantId);
                tourCreator.PharmacyLicensedProvider = PharmacyLicensedNow;
                w = new AddProductDialog(tourCreator, _products) { Owner = this };
            }
            else if (dialog == "auth") { var a = AuthWindow.ForTour(false); a.Owner = this; w = a; }
            else if (dialog == "signup") { var su = AuthWindow.ForTour(true); su.Owner = this; w = su; }
            else if (dialog == "buy") { var b = BuyWindow.ForTour(); b.Owner = this; w = b; }
            else if (dialog == "subscription") { var st = SubscriptionStatusWindow.ForTour(); st.Owner = this; w = st; }
            else if (dialog == "owner") { var o = OwnerActivateWindow.ForTour(); o.Owner = this; w = o; }
            else if (dialog == "attachproof")
            {
                // The same call the shift sales list makes (MainWindow.ProofAttach.cs),
                // on the sale this tour seeded with an InstaPay payment.
                var row = TourSaleRow(withTransferPayment: true);
                var payments = _localDb.Sales.SalePayments(row.OpId)
                    .Where(p => p.Method == "instapay" || p.Method == "vodafone_cash")
                    .ToList();
                if (payments.Count == 0)
                    throw new InvalidOperationException("tour: attachproof found no transfer payment on " + row.OpId);
                w = new AttachProofDialog(row.OpId, row.ShortId, row.Total, row.CustomerName,
                                          payments, _localDb.Outbox.PaymentMeta, _dataDir) { Owner = this };
            }
            else if (dialog == "attachproof-refused")
            {
                // The rule, not the absence of a dialog: a cash-only sale takes
                // no transfer proof, and the handler says so in StatusText. The
                // capture is of that message.
                Tabs.SelectedIndex = 3;
                var row = TourSaleRow(withTransferPayment: false);
                ShiftSalesGrid.SelectedItem = row;
                AttachProof_Click(this, null);
                if (StatusText.Text.IndexOf("إنستاباي", StringComparison.Ordinal) < 0)
                    throw new InvalidOperationException("tour: the proof refusal never reached StatusText, got: " + StatusText.Text);
                _tourProofOverride = "refused: " + StatusText.Text;
                return null;
            }
            else
            {
                var receipt = "دلوقتي كاشير - متجر تجريبي\n" +
                    "--------------------------------\n" +
                    "أرز مصري ١ كجم   ×٢   ٩٠٫٠٠\n" +
                    "زيت عباد الشمس   ×١   ٦٨٫٠٠\n" +
                    "--------------------------------\n" +
                    "الإجمالي: ١٥٨٫٠٠ جنيه\n" +
                    "الدفع: كاش\nشكراً لتسوقكم معنا";
                w = new ReceiptWindow(receipt, "01012345678") { Owner = this };
            }
            w.Show();
            return w;
        }
    }
}
#endif
