using System;
using System.Windows;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Time;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Subscription status for the settings tab: plan, expiry, days left, and
    /// the server clock state. Every number shown here (sync window, hard stop)
    /// comes from the server catalog through ClockPolicy, never from a literal.
    /// </summary>
    public partial class SubscriptionStatusWindow : Window
    {
        private readonly AccountContext _ctx;
        private readonly bool _tour;

        public SubscriptionStatusWindow(AccountContext ctx) : this(ctx, false) { }

        private SubscriptionStatusWindow(AccountContext ctx, bool tour)
        {
            InitializeComponent();
            _ctx = ctx;
            _tour = tour;
            Render(ctx == null ? null : ctx.Subscription, ctx == null ? null : ctx.ClockDecision,
                ctx == null ? null : ctx.Catalog);
            if (!tour && ctx != null)
                Loaded += async (s, e) => { await LoadAndRenderAsync(); };
        }

#if SCREENSHOT_TOUR
        /// <summary>CI screenshot only: sample subscription, no network.</summary>
        internal static SubscriptionStatusWindow ForTour()
        {
            var catalog = new CashierCatalog();
            catalog.Plans.Add(new CashierPlan { Plan = "core_quarterly", LabelAr = "3 أشهر", Months = 3, PriceEgp = 250m });
            var sub = new SubscriptionInfo
            {
                Status = "active",
                Plan = "core_quarterly",
                DaysLeft = 27,
                ExpiresAt = new DateTimeOffset(2027, 1, 30, 0, 0, 0, TimeSpan.Zero),
            };
            var clock = new ClockDecision
            {
                Status = ClockStatus.Ok,
                AllowUse = true,
                Reason = "OK",
                TrustedNowUtc = new DateTimeOffset(2026, 12, 3, 8, 42, 0, TimeSpan.Zero),
                SinceSync = TimeSpan.FromHours(2),
            };
            var w = new SubscriptionStatusWindow(null, true);
            w.Render(sub, clock, catalog);
            return w;
        }
#endif

        private async System.Threading.Tasks.Task LoadAndRenderAsync()
        {
            await _ctx.RefreshAsync();
            Render(_ctx.Subscription, _ctx.ClockDecision, _ctx.Catalog);
        }

        private void Render(SubscriptionInfo sub, ClockDecision clock, CashierCatalog catalog)
        {
            var policy = _ctx != null ? _ctx.Clock.Policy : new ClockPolicy();
            if (sub == null)
            {
                StatusChip.Text = "غير معروف";
                PlanText.Text = "-";
                ExpiryText.Text = "-";
                DaysText.Text = "-";
            }
            else if (sub.IsOwnerExempt)
            {
                StatusChip.Text = "مالك النظام - معفى من التفعيل";
                PlanText.Text = "مدى الحياة";
                ExpiryText.Text = "لا ينتهي";
                DaysText.Text = "-";
            }
            else if (sub.IsActive)
            {
                StatusChip.Text = "الاشتراك فعال";
                var plan = catalog == null ? null : catalog.Find(sub.Plan);
                PlanText.Text = sub.Lifetime
                    ? "مدى الحياة"
                    : (plan != null && !string.IsNullOrEmpty(plan.LabelAr) ? plan.LabelAr : (sub.Plan ?? "-"));
                ExpiryText.Text = sub.Lifetime
                    ? "مدى الحياة"
                    : (sub.ExpiresAt.HasValue ? sub.ExpiresAt.Value.ToLocalTime().ToString("yyyy-MM-dd") : "-");
                DaysText.Text = sub.DaysLeft.HasValue ? sub.DaysLeft.Value + " يوم" : "-";
            }
            else
            {
                StatusChip.Text = "لا يوجد اشتراك";
                PlanText.Text = "-";
                ExpiryText.Text = "-";
                DaysText.Text = "-";
            }

            if (clock == null)
            {
                SyncText.Text = "لم تتم مزامنة الساعة بعد.";
                ClockText.Text = "يلزم الاتصال بالإنترنت لضبط الساعة قبل البيع.";
                return;
            }
            var lastSync = clock.TrustedNowUtc - clock.SinceSync;
            SyncText.Text = "آخر مزامنة مع الخادم: " + lastSync.ToLocalTime().ToString("yyyy-MM-dd HH:mm") +
                            "\nيلزم الاتصال بالإنترنت كل " + policy.SyncEveryDays + " أيام لتحديث الساعة.";
            switch (clock.Status)
            {
                case ClockStatus.SyncDue:
                    ClockText.Text = "حان وقت المزامنة. البيع يعمل، لكن صِل الجهاز بالإنترنت قريباً.";
                    break;
                case ClockStatus.Blocked:
                    ClockText.Text = "توقف البيع: مرت أكثر من " + policy.HardStopDays +
                                     " أيام بدون مزامنة. اتصل بالإنترنت واضغط مزامنة الآن.";
                    break;
                case ClockStatus.Tampered:
                    ClockText.Text = "تم اكتشاف تغيير في ساعة الجهاز. اضغط مزامنة الآن لضبط الوقت من الخادم.";
                    break;
                case ClockStatus.NeverSynced:
                    ClockText.Text = "الساعة لم تُضبط من الخادم بعد. اضغط مزامنة الآن.";
                    break;
                default:
                    ClockText.Text = "الساعة مضبوطة من الخادم.";
                    break;
            }
        }

        private async void Sync_Click(object sender, RoutedEventArgs e)
        {
            if (_tour || _ctx == null) return;
            SyncButton.IsEnabled = false;
            MessageText.Text = "";
            try
            {
                await LoadAndRenderAsync();
                MessageText.Text = _ctx.ClockDecision != null && _ctx.ClockDecision.AllowUse
                    ? "تمت المزامنة."
                    : "تعذر ضبط الساعة. تحقق من الاتصال بالإنترنت.";
            }
            catch (Exception ex)
            {
                MessageText.Text = "تعذرت المزامنة: " + ex.Message;
            }
            finally
            {
                SyncButton.IsEnabled = true;
            }
        }

        private void Buy_Click(object sender, RoutedEventArgs e)
        {
            if (_ctx == null) return;
            var isOwner = _ctx.Subscription != null && _ctx.Subscription.IsOwnerExempt;
            new BuyWindow(_ctx, _ctx.Catalog, _ctx.Subscription, isOwner) { Owner = this }.ShowDialog();
            if (!_tour) Render(_ctx.Subscription, _ctx.ClockDecision, _ctx.Catalog);
        }
    }
}
