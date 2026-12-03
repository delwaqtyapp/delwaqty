using System;
using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using Delwaqty.Pos.Core.Licensing;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// The platform owner's panel (approved mockup): activate a customer's
    /// subscription by e-mail, phone or username for N months or lifetime, or
    /// make a single-use code for a buyer who paid through support. The server
    /// refuses both calls for anyone who is not the owner.
    /// </summary>
    public partial class OwnerActivateWindow : Window
    {
        private readonly AccountContext _ctx;
        private readonly bool _tour;

        public OwnerActivateWindow(AccountContext ctx) : this(ctx, false) { }

        private OwnerActivateWindow(AccountContext ctx, bool tour)
        {
            InitializeComponent();
            // Shared brushes: this window can open before the main window exists.
            ThemeManager.Apply(this, ThemeManager.IsDay);
            _ctx = ctx;
            _tour = tour;
        }

#if SCREENSHOT_TOUR
        /// <summary>CI screenshot only: sample values, no network.</summary>
        internal static OwnerActivateWindow ForTour()
        {
            var w = new OwnerActivateWindow(null, true);
            w.IdentifierBox.Text = "ahmed_shop";
            w.CodeOut.Text = "1234-5678-9012";
            w.ResultText.Text = "تم تفعيل الاشتراك: 3 أشهر.";
            return w;
        }
#endif

        /// <summary>The owner reads the code out to the customer, so copying it beats retyping.</summary>
        private void Copy_Click(object sender, RoutedEventArgs e)
        {
            var code = (CodeOut.Text ?? "").Trim();
            if (code.Length == 0)
            {
                ResultText.Text = "اعمل كود الأول، وبعدها انسخه.";
                return;
            }
            try
            {
                Clipboard.SetText(code);
                ResultText.Text = "الكود اتنسخ.";
            }
            catch (Exception)
            {
                ResultText.Text = "الكود: " + code;
            }
        }

        private void Activate1_Click(object sender, RoutedEventArgs e) { Activate(1); }
        private void Activate2_Click(object sender, RoutedEventArgs e) { Activate(2); }
        private void Activate3_Click(object sender, RoutedEventArgs e) { Activate(3); }
        private void Activate6_Click(object sender, RoutedEventArgs e) { Activate(6); }
        private void Activate12_Click(object sender, RoutedEventArgs e) { Activate(12); }
        private void ActivateLifetime_Click(object sender, RoutedEventArgs e) { Activate(null); }

        private async void Activate(int? months)
        {
            if (_tour || _ctx == null) return;
            var identifier = (IdentifierBox.Text ?? "").Trim();
            if (identifier.Length == 0)
            {
                ResultText.Text = "اكتب البريد أو اسم المستخدم أو رقم هاتف العميل.";
                return;
            }
            ResultText.Text = "جارٍ التحقق من الحساب...";
            try
            {
                // Activation by phone does not require a verified number, so the
                // owner must SEE whose account he is about to license before the
                // grant happens - a mistyped digit must not silently subscribe a
                // stranger (626).
                var who = await _ctx.OwnerResolveAsync(identifier);
                if (!who.Ok)
                {
                    ResultText.Text = ResolveMessage(who.Reason);
                    return;
                }
                var confirm = MessageBox.Show(
                    "الحساب: " + Identity(who) + "\n" + SubscriptionLine(who) + "\n\n" +
                    "تأكيد تفعيل " + (months.HasValue ? months.Value + " شهر" : "مدى الحياة") + " لهذا الحساب؟",
                    "تأكيد التفعيل", MessageBoxButton.YesNo, MessageBoxImage.Question);
                if (confirm != MessageBoxResult.Yes)
                {
                    ResultText.Text = "لم يتم التفعيل. راجع البريد أو الرقم ثم حاول مرة أخرى.";
                    return;
                }
                ResultText.Text = "جارٍ التفعيل...";
                var res = await _ctx.OwnerActivateAsync(identifier, months);
                ResultText.Text = ActivateMessage(res, months);
            }
            catch (Exception ex)
            {
                ResultText.Text = "تعذر التفعيل: " + ex.Message;
            }
        }

        /// <summary>Name, login handle, phone and shops - enough to spot a wrong number.</summary>
        private static string Identity(OwnerAccount who)
        {
            var name = string.IsNullOrEmpty(who.FullName) ? "(بلا اسم)" : who.FullName;
            var handle = !string.IsNullOrEmpty(who.Email)
                ? who.Email
                : (!string.IsNullOrEmpty(who.Username) ? who.Username : (who.Phone ?? "-"));
            var line = name + " - " + handle;
            if (!string.IsNullOrEmpty(who.Username) && !string.IsNullOrEmpty(who.Email))
                line += " (" + who.Username + ")";
            if (!string.IsNullOrEmpty(who.Phone)) line += "\nرقم الهاتف: " + who.Phone;
            if (who.Shops.Count > 0) line += "\nالمتاجر: " + string.Join("، ", who.Shops);
            return line;
        }

        private static string SubscriptionLine(OwnerAccount who)
        {
            if (who.OwnerExempt) return "هذا الحساب هو مالك النظام (معفى من التفعيل).";
            if (who.Lifetime) return "مشترك مدى الحياة بالفعل، والتفعيل لن يغيّر شيئاً.";
            if (who.ExpiresAt.HasValue)
                return "مشترك حالياً حتى " + who.ExpiresAt.Value.ToLocalTime().ToString("yyyy-MM-dd") + ".";
            return "لا يوجد اشتراك حالي.";
        }

        private static string ResolveMessage(string reason)
        {
            switch (reason)
            {
                case "USER_NOT_FOUND": return "لا يوجد حساب بهذا البريد أو اسم المستخدم أو الرقم. راجع البيانات قبل التفعيل.";
                case "AMBIGUOUS_IDENTIFIER": return "هذا المعرّف يطابق أكثر من حساب. استخدم البريد الإلكتروني.";
                case "IDENTIFIER_REQUIRED": return "اكتب معرّف العميل.";
                case "OWNER_ONLY": return "هذه الشاشة لمالك النظام فقط.";
                case "NETWORK": return "لا يوجد اتصال بالخادم. تحقق من الإنترنت وحاول مرة أخرى.";
                default: return "تعذر التحقق من الحساب: " + (reason ?? "خطأ غير معروف");
            }
        }

        private async void CreateCode_Click(object sender, RoutedEventArgs e)
        {
            if (_tour || _ctx == null) return;
            CodeOut.Text = "";
            int? months = SelectedMonths();
            try
            {
                var res = await _ctx.OwnerCreateCodeAsync(months);
                if (res.Ok && !string.IsNullOrEmpty(res.Code))
                {
                    CodeOut.Text = res.Code;
                    ResultText.Text = "كود " + (months.HasValue ? months.Value + " شهر" : "مدى الحياة") +
                                      ". انسخه الآن وأرسله للعميل: لن يظهر مرة أخرى.";
                    return;
                }
                ResultText.Text = res.Reason == "OWNER_ONLY"
                    ? "هذه الشاشة لمالك النظام فقط."
                    : "تعذر إنشاء الكود: " + (res.Reason ?? res.Error ?? "خطأ غير معروف");
            }
            catch (Exception ex)
            {
                ResultText.Text = "تعذر إنشاء الكود: " + ex.Message;
            }
        }

        private int? SelectedMonths()
        {
            var item = CodeMonths.SelectedItem as ComboBoxItem;
            if (item == null) return 1;
            var tag = item.Tag as string;
            int n;
            if (tag == null || !int.TryParse(tag, NumberStyles.Integer, CultureInfo.InvariantCulture, out n)) return 1;
            return n == 0 ? (int?)null : n;
        }

        private static string ActivateMessage(ActivationResult res, int? months)
        {
            if (res.Ok)
            {
                if (res.AlreadyLifetime)
                    return "العميل مشترك مدى الحياة بالفعل. لم يتم تغيير اشتراكه.";
                var covered = res.ShopsCovered > 0 ? " ويغطي " + res.ShopsCovered + " فرع." : ".";
                return "تم تفعيل الاشتراك" + (months.HasValue ? " لمدة " + months.Value + " شهر" : " مدى الحياة") + covered;
            }
            switch (res.Reason)
            {
                case "OWNER_ONLY": return "هذه الشاشة لمالك النظام فقط.";
                case "USER_NOT_FOUND": return "لا يوجد حساب بهذا البريد أو اسم المستخدم أو الرقم.";
                case "AMBIGUOUS_IDENTIFIER": return "هذا المعرّف يطابق أكثر من حساب. استخدم البريد الإلكتروني.";
                case "INVALID_MONTHS": return "المدة غير صحيحة.";
                case "IDENTIFIER_REQUIRED": return "اكتب معرّف العميل.";
                case "NETWORK": return "لا يوجد اتصال بالخادم. تحقق من الإنترنت وحاول مرة أخرى.";
                default: return "تعذر التفعيل: " + (res.Reason ?? res.Error ?? "خطأ غير معروف");
            }
        }
    }
}
