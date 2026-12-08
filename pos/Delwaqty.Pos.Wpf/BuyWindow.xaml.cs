using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Text;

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
            // The shared brushes; the buy screen can open before the main window
            // has been shown (startup gate), so the palette is initialised here.
            ThemeManager.InitForStartup();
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
                var failed = new TextBlock
                {
                    Text = "تعذر تحميل الباقات. تحقق من الاتصال وحاول مرة أخرى.",
                    FontSize = 14,
                    FontWeight = FontWeights.SemiBold,
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(2, 6, 2, 0),
                };
                failed.SetResourceReference(TextBlock.ForegroundProperty, "CancelFg");
                PlansPanel.Children.Add(failed);
                CtaButton.Content = "كلّم الدعم للاشتراك";
                return;
            }

            SupportText.Text = string.IsNullOrEmpty(catalog.SupportWhatsApp) ? "—" : catalog.SupportWhatsApp;

            CashierPlan annual = null;
            foreach (var plan in catalog.Plans)
            {
                if (plan.Months == 12) annual = plan;
                PlansPanel.Children.Add(PlanCard(plan));
            }

            // One primary action: the year, when the owner has priced it.
            CtaButton.Content = annual != null && annual.HasPrice
                ? "اشتراك سنة — " + MoneyText.Money(annual.PriceEgp.Value) + " ج.م"
                : "كلّم الدعم للاشتراك";
        }

        /// <summary>
        /// One plan card, in the order the server sends them. The year carries the
        /// best-value mark; nothing here knows a price, so an unpriced plan says so.
        /// </summary>
        private static Border PlanCard(CashierPlan plan)
        {
            bool best = plan.Months == 12;

            var card = new Border
            {
                CornerRadius = new CornerRadius(16),
                BorderThickness = new Thickness(1.5),
                Margin = new Thickness(4, 0, 4, 0),
                Padding = new Thickness(8, 14, 8, 14),
            };
            card.SetResourceReference(Border.BackgroundProperty, best ? "TotalBg" : "TileBg");
            card.SetResourceReference(Border.BorderBrushProperty, best ? "GoldText" : "TileBorder");

            var stack = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center };

            if (best)
            {
                var badge = new TextBlock
                {
                    Text = "أفضل قيمة",
                    FontSize = 11,
                    FontWeight = FontWeights.Bold,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 0, 0, 4),
                };
                badge.SetResourceReference(TextBlock.ForegroundProperty, "GoldText");
                stack.Children.Add(badge);
            }

            var name = new TextBlock
            {
                Text = plan.LabelAr ?? plan.Plan,
                FontSize = 13.5,
                FontWeight = FontWeights.Bold,
                HorizontalAlignment = HorizontalAlignment.Center,
                TextAlignment = TextAlignment.Center,
                TextWrapping = TextWrapping.Wrap,
            };
            name.SetResourceReference(TextBlock.ForegroundProperty, "TextMain");
            stack.Children.Add(name);

            var price = new TextBlock
            {
                Text = plan.HasPrice ? MoneyText.Money(plan.PriceEgp.Value) : "—",
                FontSize = 22,
                FontWeight = FontWeights.Black,
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 6, 0, 0),
            };
            price.SetResourceReference(TextBlock.ForegroundProperty, plan.HasPrice ? "GoldText" : "TextSub");
            stack.Children.Add(price);

            var per = new TextBlock
            {
                Text = PerMonth(plan),
                FontSize = 10.5,
                FontWeight = FontWeights.SemiBold,
                HorizontalAlignment = HorizontalAlignment.Center,
                TextAlignment = TextAlignment.Center,
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 3, 0, 0),
            };
            per.SetResourceReference(TextBlock.ForegroundProperty, "TextSub");
            stack.Children.Add(per);

            card.Child = stack;
            return card;
        }

        private static string PerMonth(CashierPlan plan)
        {
            if (!plan.HasPrice) return "السعر قريبا";
            if (plan.Months == null || plan.Months <= 0) return "دفعة واحدة";
            var months = plan.Months.Value;
            if (months == 1) return "ج.م / شهر";
            return MoneyText.Money(plan.PriceEgp.Value / months) + " ج.م / شهر";
        }

        /// <summary>
        /// Paying happens on WhatsApp: the number is what the buyer needs, so the
        /// button puts it on the clipboard rather than opening a link that could
        /// dial the wrong country code.
        /// </summary>
        private void Support_Click(object sender, RoutedEventArgs e)
        {
            var number = (SupportText.Text ?? "").Trim();
            if (string.IsNullOrEmpty(number) || number == "—")
            {
                CodeMessage.Text = "رقم الدعم مش ظاهر دلوقتي — جرّب تدخل كود التفعيل فوق.";
                return;
            }
            try
            {
                Clipboard.SetText(number);
                CodeMessage.Text = "الرقم اتنسخ. ابعت للدعم على واتساب مع إثبات الدفع، وهيوصلك كود التفعيل.";
            }
            catch (Exception)
            {
                CodeMessage.Text = "الرقم: " + number;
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
