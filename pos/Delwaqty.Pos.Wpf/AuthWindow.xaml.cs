using System;
using System.Windows;
using Delwaqty.Pos.Core.Auth;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Login and create-account, per the approved mockup: one identifier field
    /// (e-mail, verified phone or username) and a password. Sign-in goes
    /// through the platform's auth-login-identifier edge function.
    /// </summary>
    public partial class AuthWindow : Window
    {
        private readonly AccountContext _ctx;
        private readonly bool _tour;
        /// <summary>
        /// The account exists and is signed in, but its login username is not
        /// on it yet: the next click only retries the username, never the
        /// sign-up (which would come back "e-mail already registered").
        /// </summary>
        private bool _accountCreated;

        public AuthWindow(AccountContext ctx) : this(ctx, false) { }

        private AuthWindow(AccountContext ctx, bool tour)
        {
            InitializeComponent();
            _ctx = ctx;
            _tour = tour;
            Loaded += (s, e) => IdentifierBox.Focus();
        }

#if SCREENSHOT_TOUR
        /// <summary>CI screenshot only: sample values, no network, no account.</summary>
        internal static AuthWindow ForTour(bool signUp)
        {
            var w = new AuthWindow(null, true);
            if (signUp) w.ShowSignUp();
            else
            {
                w.IdentifierBox.Text = "01012345678";
                w.PasswordBox.Password = "demo-pass";
            }
            w.FullNameBox.Text = "أحمد محمود";
            w.PhoneBox.Text = "01012345678";
            w.EmailBox.Text = "ahmed@shop.eg";
            w.UsernameBox.Text = "ahmed_shop";
            return w;
        }
#endif

        private void ShowSignUp()
        {
            LoginPanel.Visibility = Visibility.Collapsed;
            SignUpPanel.Visibility = Visibility.Visible;
            TitleText.Text = "إنشاء حساب جديد";
            SubtitleText.Text = "أهلاً بك في دلوقتي كاشير خلال دقائق";
            ErrorText.Text = "";
        }

        private void ShowLogin()
        {
            SignUpPanel.Visibility = Visibility.Collapsed;
            LoginPanel.Visibility = Visibility.Visible;
            TitleText.Text = "تسجيل الدخول";
            SubtitleText.Text = "مرحباً بك في دلوقتي كاشير";
            ErrorText.Text = "";
        }

        private void GoSignUp_Click(object sender, System.Windows.Input.MouseButtonEventArgs e) { ShowSignUp(); }
        private void GoLogin_Click(object sender, System.Windows.Input.MouseButtonEventArgs e) { ShowLogin(); }

        private async void Login_Click(object sender, RoutedEventArgs e)
        {
            if (_tour || _ctx == null) return;
            var identifier = (IdentifierBox.Text ?? "").Trim();
            var password = PasswordBox.Password ?? "";
            if (identifier.Length == 0 || password.Length == 0)
            {
                ErrorText.Text = "اكتب البريد أو اسم المستخدم وكلمة السر.";
                return;
            }
            SetBusy(true);
            ErrorText.Text = "";
            try
            {
                var res = await _ctx.SignInAsync(identifier, password);
                if (res.Ok)
                {
                    DialogResult = true;
                    return;
                }
                ErrorText.Text = LoginMessage(res);
            }
            catch (Exception ex)
            {
                ErrorText.Text = "تعذر تسجيل الدخول: " + ex.Message;
            }
            finally
            {
                SetBusy(false);
            }
        }

        private async void SignUp_Click(object sender, RoutedEventArgs e)
        {
            if (_tour || _ctx == null) return;
            var fullName = (FullNameBox.Text ?? "").Trim();
            var phone = (PhoneBox.Text ?? "").Trim();
            var email = (EmailBox.Text ?? "").Trim();
            var username = (UsernameBox.Text ?? "").Trim();
            var password = NewPasswordBox.Password ?? "";
            var confirm = ConfirmPasswordBox.Password ?? "";
            if (fullName.Length == 0 || email.Length == 0 || username.Length == 0 || password.Length == 0)
            {
                ErrorText.Text = "املأ الاسم والبريد واسم المستخدم وكلمة السر.";
                return;
            }
            if (password != confirm)
            {
                ErrorText.Text = "كلمتا السر غير متطابقتين.";
                return;
            }
            if (_accountCreated)
            {
                await RetryUsernameAsync(username);
                return;
            }
            SetBusy(true);
            ErrorText.Text = "";
            try
            {
                var res = await _ctx.SignUpAsync(email, password, fullName, phone, username);
                if (res.Ok && res.Session != null && !res.UsernameClaimed)
                {
                    // The account is made; the login name is not. Say which and
                    // keep the screen open so the buyer can pick another.
                    _accountCreated = true;
                    ErrorText.Text = UsernameMessage(res.UsernameReason);
                    return;
                }
                if (res.Ok && res.Session != null)
                {
                    DialogResult = true;
                    return;
                }
                if (res.Ok && res.NeedsEmailConfirm)
                {
                    ErrorText.Text = "تم إنشاء الحساب. أكّد بريدك من الرسالة التي وصلتك ثم سجّل الدخول، وسنطلب اسم المستخدم بعد التأكيد.";
                    return;
                }
                ErrorText.Text = res.Reason == "EMAIL_TAKEN"
                    ? "البريد مستخدم بالفعل. جرّب تسجيل الدخول."
                    : "تعذر إنشاء الحساب: " + (res.Reason ?? res.Error ?? "خطأ غير معروف");
            }
            catch (Exception ex)
            {
                ErrorText.Text = "تعذر إنشاء الحساب: " + ex.Message;
            }
            finally
            {
                SetBusy(false);
            }
        }

        /// <summary>Second attempt at the username on an account that already exists.</summary>
        private async System.Threading.Tasks.Task RetryUsernameAsync(string username)
        {
            if (username.Length == 0)
            {
                ErrorText.Text = "اكتب اسم المستخدم.";
                return;
            }
            SetBusy(true);
            ErrorText.Text = "";
            try
            {
                var claim = await _ctx.ClaimUsernameAsync(username);
                if (claim.Ok)
                {
                    DialogResult = true;
                    return;
                }
                ErrorText.Text = UsernameMessage(claim.Reason);
            }
            catch (Exception ex)
            {
                ErrorText.Text = "تعذر حفظ اسم المستخدم: " + ex.Message;
            }
            finally
            {
                SetBusy(false);
            }
        }

        private static string UsernameMessage(string reason)
        {
            switch (reason)
            {
                case "USERNAME_TAKEN":
                    return "تم إنشاء الحساب، لكن اسم المستخدم محجوز لحساب آخر. اختر اسماً آخر واضغط إنشاء الحساب مرة أخرى.";
                case "INVALID_USERNAME":
                    return "اسم المستخدم غير مناسب: من 3 إلى 30 حرفاً إنجليزياً أو رقماً أو _ بدون مسافات، وليس أرقاماً فقط.";
                case "TOO_MANY_CHANGES":
                    return "تم تغيير اسم المستخدم مرات كثيرة اليوم. جرّب غداً.";
                case "NETWORK":
                    return "تم إنشاء الحساب، لكن لا يوجد اتصال لحفظ اسم المستخدم. تحقق من الإنترنت ثم اضغط إنشاء الحساب مرة أخرى.";
                case "EMAIL_CONFIRM_REQUIRED":
                    return "أكّد بريدك أولاً، وبعد تسجيل الدخول سنطلب منك اسم المستخدم.";
                default:
                    return "تم إنشاء الحساب، لكن لم يُحفظ اسم المستخدم" +
                           (string.IsNullOrEmpty(reason) ? "." : " (" + reason + ").");
            }
        }

        private void Buy_Click(object sender, RoutedEventArgs e)
        {
            if (_tour || _ctx == null) return;
            var win = new BuyWindow(_ctx, null, null, false) { Owner = this };
            win.ShowDialog();
        }

        private void SetBusy(bool busy)
        {
            LoginButton.IsEnabled = !busy;
            SignUpButton.IsEnabled = !busy;
            BuyButton.IsEnabled = !busy;
        }

        private static string LoginMessage(LoginResult res)
        {
            switch (res.Outcome)
            {
                case LoginOutcome.InvalidCredentials:
                    return "البريد أو اسم المستخدم أو كلمة السر غير صحيحة.";
                case LoginOutcome.TooManyAttempts:
                    return "محاولات كثيرة. انتظر عشر دقائق ثم حاول مرة أخرى.";
                case LoginOutcome.NotDeployed:
                    return "خدمة تسجيل الدخول غير متاحة على هذا الإصدار. اتصل بالدعم.";
                case LoginOutcome.Unavailable:
                    return "الخادم مشغول الآن. حاول بعد قليل.";
                case LoginOutcome.Network:
                    return "لا يوجد اتصال بالإنترنت. تحقق من الشبكة وحاول مرة أخرى.";
                default:
                    return "تعذر تسجيل الدخول. حاول مرة أخرى.";
            }
        }
    }
}
