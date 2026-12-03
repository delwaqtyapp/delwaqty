using System.Windows;
using System.Windows.Controls;
using Delwaqty.Pos.Core.Staff;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// First-password step: a staff member who signed in with the one-time password sets their
    /// own. Code-only (no XAML). Shown by StaffSignInDialog when the manager reports
    /// NeedsNewPassword; closes with DialogResult true once the password is set, the server
    /// barrier is cleared and the fresh sign-in succeeded. Cancel returns false and the caller
    /// signs the person out (the one-time session is never kept).
    /// </summary>
    public sealed class StaffNewPasswordDialog : Window
    {
        private readonly PasswordBox _new = new PasswordBox { Padding = new Thickness(8) };
        private readonly PasswordBox _confirm = new PasswordBox { Padding = new Thickness(8) };
        private readonly TextBlock _error = new TextBlock { Foreground = System.Windows.Media.Brushes.Firebrick, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 8, 0, 0) };
        private readonly Button _go = new Button { Content = "حفظ ودخول", Padding = new Thickness(16, 8, 16, 8), Margin = new Thickness(0, 12, 0, 0), IsDefault = true };
        private readonly Button _cancel = new Button { Content = "إلغاء", Padding = new Thickness(16, 8, 16, 8), Margin = new Thickness(0, 8, 0, 0), IsCancel = true };
        private readonly StaffSessionManager _manager;
        private readonly string _merchantId;
        private readonly string _oneTimePassword;

        public StaffNewPasswordDialog(StaffSessionManager manager, string merchantId, string oneTimePassword)
        {
            _manager = manager;
            _merchantId = merchantId;
            _oneTimePassword = oneTimePassword;
            Title = "دلوقتي كاشير - كلمة مرور جديدة";
            Width = 420; SizeToContent = SizeToContent.Height;
            FlowDirection = FlowDirection.RightToLeft;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;
            ResizeMode = ResizeMode.NoResize; FontSize = 16;

            var panel = new StackPanel { Margin = new Thickness(24) };
            var who = manager.PendingMember;
            panel.Children.Add(new TextBlock
            {
                Text = "أهلا " + (who == null ? "" : (string.IsNullOrWhiteSpace(who.FullName) ? who.Username : who.FullName)) +
                       ". هذه أول مرة تدخل. اختر كلمة مرور خاصة بك (8 أحرف على الأقل).",
                TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 12)
            });
            panel.Children.Add(new TextBlock { Text = "كلمة المرور الجديدة:" });
            panel.Children.Add(_new);
            panel.Children.Add(new TextBlock { Text = "أعد كتابتها:", Margin = new Thickness(0, 8, 0, 0) });
            panel.Children.Add(_confirm);
            panel.Children.Add(_go);
            panel.Children.Add(_cancel);
            panel.Children.Add(_error);
            Content = panel;
            _go.Click += Go_Click;
        }

        private async void Go_Click(object sender, RoutedEventArgs e)
        {
            _error.Text = "";
            var problem = StaffPasswordRules.Check(_new.Password, _confirm.Password, _oneTimePassword);
            if (problem != StaffPasswordRules.Problem.None) { _error.Text = StaffPasswordRules.MessageFor(problem); return; }
            _go.IsEnabled = false;
            var pw = _new.Password;
            var res = await _manager.CompleteFirstPasswordAsync(_merchantId, pw);
            if (res.Ok) { _new.Clear(); _confirm.Clear(); DialogResult = true; return; }
            switch (res.Outcome)
            {
                case StaffPasswordOutcome.Rejected: _error.Text = "كلمة المرور غير مقبولة. اختر كلمة أقوى."; break;
                case StaffPasswordOutcome.SessionExpired: _error.Text = "انتهت الجلسة. أغلق هذه النافذة وسجّل الدخول بكلمة المرور المؤقتة من جديد."; break;
                case StaffPasswordOutcome.RateLimited: _error.Text = "محاولات كثيرة. انتظر قليلا ثم حاول مرة أخرى."; break;
                case StaffPasswordOutcome.Network: _error.Text = "لا يوجد اتصال بالإنترنت. حاول مرة أخرى."; break;
                case StaffPasswordOutcome.SignInAfterFailed: _error.Text = "تم حفظ كلمة المرور. اضغط حفظ ودخول مرة أخرى."; break;
                default: _error.Text = "تعذر حفظ كلمة المرور الآن. حاول مرة أخرى."; break;
            }
            _go.IsEnabled = true;
        }
    }
}
