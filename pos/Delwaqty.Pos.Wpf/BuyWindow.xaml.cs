using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using Delwaqty.Pos.Core.Licensing;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// The buy screen: plans and prices come from the server catalog (never
    /// hardcoded), a plan whose price the owner has not set shows
    /// "السعر قريبا", the support number comes from the server config, and a
    /// buyer who paid through support types the code here.
    /// </summary>
    public partial class BuyWindow : Window
    {
        private readonly AccountContext _ctx;
        private readonly bool _tour;

        public BuyWindow(AccountContext ctx, CashierCatalog catalog, SubscriptionInfo subscription, bool isOwner)
            : this(ctx, catalog, isOwner, false) { }

        private BuyWindow(AccountContext ctx, CashierCatalog catalog, bool isOwner, bool tour)
        {
            InitializeComponent();
            _ctx = ctx;
            _tour = tour;
            if (isOwner) OwnerButton.Visibility = Visibility.Visible;
            Render(catalog);
            if (!tour && ctx != null && catalog == null) Loaded += async (s, e) => await LoadAsync();
        }

#if SCREENSHOT_TOUR
        /// <summary>
        /// CI screenshot only. The fixture mirrors the seeded server catalog so
        /// the screen looks real; it is compiled out of shipped builds and is
        /// never read by production code (prices always come from the server).
        /// </summary>
        internal static BuyWindow ForTour()
        {
            var catalog = new CashierCatalog();
            catalog.Config["support_whatsapp"] = "01555570885";
            catalog.Plans.Add(new CashierPlan { Plan = "core_monthly", LabelAr = "شهر واحد", Months = 1, PriceEgp = 100m });
            catalog.Plans.Add(new CashierPlan { Plan = "core_bimonthly", LabelAr = "شهرين", Months = 2, PriceEgp = 180m });
            catalog.Plans.Add(new CashierPlan { Plan = "core_quarterly", LabelAr = "3 أشهر", Months = 3, PriceEgp = 250m });
            catalog.Plans.Add(new CashierPlan { Plan = "core_semiannual", LabelAr = "6 أشهر", Months = 6, PriceEgp = 480m });
            catalog.Plans.Add(new CashierPlan { Plan = "core_annual", LabelAr = "12 شهر", Months = 12, PriceEgp = 960m });
            catalog.Plans.Add(new CashierPlan { Plan = "core_lifetime", LabelAr = "مدى الحياة", Months = null, PriceEgp = 3999m });
            var w = new BuyWindow(null, catalog, false, true);
            w.CodeBox.Text = "1234-5678-9012";
            return w;
        }
#endif

        private async System.Threading.Tasks.Task LoadAsync()
        {
            await _ctx.LoadCatalogAsync();
            Render(_ctx.Catalog);
        }

        private void Render(CashierCatalog catalog)
        {
            PlansPanel.Children.Clear();
            if (catalog == null)
            {
                var err = new TextBlock
                {
                    Text = "تعذر تحميل الباقات. تحقق من الاتصال وحاول مرة أخرى.",
                    TextWrapping = TextWrapping.Wrap,
                };
                err.SetResourceReference(TextBlock.ForegroundProperty, "CancelFg"); // theme brush, readable day and night
                PlansPanel.Children.Add(err);
                return;
            }
            SupportText.Text = string.IsNullOrEmpty(catalog.SupportWhatsApp) ? "-" : catalog.SupportWhatsApp;
            foreach (var plan in catalog.Plans)
            {
                var row = new Border
                {
                    CornerRadius = new CornerRadius(12),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(12, 10, 12, 10),
                    Margin = new Thickness(0, 0, 0, 8),
                };
                row.SetResourceReference(Border.BackgroundProperty, "TileBg");
                row.SetResourceReference(Border.BorderBrushProperty, "TileBorder");
                var grid = new Grid();
                grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                var name = new TextBlock
                {
                    Text = plan.LabelAr ?? plan.Plan,
                    FontSize = 17,
                    FontWeight = FontWeights.SemiBold,
                    VerticalAlignment = VerticalAlignment.Center,
                };
                var price = new TextBlock
                {
                    Text = plan.HasPrice ? (plan.PriceEgp.Value.ToString("0") + " جنيه") : "السعر قريبا",
                    FontSize = 17,
                    FontWeight = FontWeights.Bold,
                    VerticalAlignment = VerticalAlignment.Center,
                };
                name.SetResourceReference(TextBlock.ForegroundProperty, "TextMain");
                price.SetResourceReference(TextBlock.ForegroundProperty, plan.HasPrice ? "GoldText" : "TextSub");
                Grid.SetColumn(name, 0);
                Grid.SetColumn(price, 1);
                grid.Children.Add(name);
                grid.Children.Add(price);
                row.Child = grid;
                PlansPanel.Children.Add(row);
                if (plan.IsLifetime)
                {
                    var note = new TextBlock
                    {
                        Text = "دعم فني سنة ببلاش، بعدها 30 جنيه/شهر اختياري",
                        FontSize = 12,
                        Margin = new Thickness(4, 0, 4, 10),
                        TextWrapping = TextWrapping.Wrap,
                    };
                    note.SetResourceReference(TextBlock.ForegroundProperty, "TextSub");
                    PlansPanel.Children.Add(note);
                }
            }
        }

        private async void Redeem_Click(object sender, RoutedEventArgs e)
        {
            if (_tour || _ctx == null) return;
            var code = (CodeBox.Text ?? "").Trim();
            if (code.Length == 0)
            {
                CodeMessage.Text = "اكتب كود التفعيل أولاً.";
                return;
            }
            RedeemButton.IsEnabled = false;
            CodeMessage.Text = "";
            try
            {
                if (!_ctx.SignedIn)
                {
                    CodeMessage.Text = "سجّل حساب أولاً من شاشة الدخول، ثم أدخل الكود هنا.";
                    return;
                }
                var res = await _ctx.RedeemCodeAsync(code);
                if (res.Ok)
                {
                    // Take the grant into the context first: the startup gate
                    // re-decides from AccountContext.Subscription the moment
                    // this window closes, and a stale "none" here is what put
                    // a just-redeemed shop on a locked till (#1359).
                    _ctx.ApplyActivation(res);
                    CodeMessage.Text = "تم تفعيل الاشتراك بنجاح.";
                    await _ctx.RefreshAsync();
                    DialogResult = true;
                    return;
                }
                CodeMessage.Text = RedeemMessage(res.Reason);
            }
            catch (Exception ex)
            {
                CodeMessage.Text = "تعذر التفعيل: " + ex.Message;
            }
            finally
            {
                RedeemButton.IsEnabled = true;
            }
        }

        private static string RedeemMessage(string reason)
        {
            switch (reason)
            {
                case "UNKNOWN_CODE": return "الكود غير صحيح. راجع الكود مع الدعم.";
                case "CODE_USED": return "هذا الكود مستخدم بالفعل.";
                case "CODE_EXPIRED": return "انتهت صلاحية هذا الكود. اطلب كوداً جديداً من الدعم.";
                case "CODE_REVOKED": return "تم إلغاء هذا الكود. تواصل مع الدعم.";
                case "TOO_MANY_ATTEMPTS": return "محاولات كثيرة. انتظر ساعة ثم حاول مرة أخرى.";
                case "NETWORK": return "لا يوجد اتصال بالخادم. تحقق من الإنترنت وحاول مرة أخرى.";
                default: return "تعذر التفعيل. تواصل مع الدعم.";
            }
        }

        private void Owner_Click(object sender, RoutedEventArgs e)
        {
            if (_ctx == null) return;
            new OwnerActivateWindow(_ctx) { Owner = this }.ShowDialog();
        }
    }
}
