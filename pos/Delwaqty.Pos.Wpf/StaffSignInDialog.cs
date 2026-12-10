using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using Delwaqty.Pos.Core.Staff;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Pick a person from the shop's staff roster and sign them in. Code-only (no
    /// XAML) so it stays out of the selling-screen redesign. The caller opens it
    /// before a shift starts and from "switch staff"; on success
    /// <see cref="StaffSessionManager.ActingStaffId"/> names who is at the till.
    /// The owner path is not here: the owner keeps the device session.
    /// </summary>
    public sealed class StaffSignInDialog : Window
    {
        private readonly ComboBox _people = new ComboBox { Padding = new Thickness(8), DisplayMemberPath = "Label" };
        private readonly PasswordBox _password = new PasswordBox { Padding = new Thickness(8) };
        private readonly TextBlock _error = new TextBlock { Foreground = System.Windows.Media.Brushes.Firebrick, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 8, 0, 0) };
        private readonly Button _go = new Button { Content = "دخول", Padding = new Thickness(16, 8, 16, 8), Margin = new Thickness(0, 12, 0, 0), IsDefault = true };
        private readonly StaffSessionManager _manager;
        private readonly string _merchantId;
        // username, password -> the offline answer. Null when this till has no offline path.
        private readonly System.Func<string, string, OfflineSignInResult> _offline;

        private sealed class Row
        {
            public StaffMember Member;
            public string Label { get { return string.IsNullOrWhiteSpace(Member.FullName) ? Member.Username : Member.FullName; } }
        }

        public StaffSignInDialog(StaffSessionManager manager, StaffRoster roster, string merchantId,
            System.Func<string, string, OfflineSignInResult> offline = null)
        {
            _manager = manager;
            _merchantId = merchantId;
            _offline = offline;
            Title = "دلوقتي كاشير - دخول الموظف";
            Width = 420; SizeToContent = SizeToContent.Height;
            FlowDirection = FlowDirection.RightToLeft;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;
            ResizeMode = ResizeMode.NoResize; FontSize = 16;

            var rows = new List<Row>();
            if (roster != null)
                foreach (var m in roster.SignInCandidates()) rows.Add(new Row { Member = m });
            _people.ItemsSource = rows;
            if (rows.Count > 0) _people.SelectedIndex = 0;

            var panel = new StackPanel { Margin = new Thickness(24) };
            panel.Children.Add(new TextBlock { Text = "اختر اسمك واكتب كلمة المرور.", Margin = new Thickness(0, 0, 0, 12) });
            panel.Children.Add(_people);
            panel.Children.Add(new TextBlock { Text = "كلمة المرور:", Margin = new Thickness(0, 8, 0, 0) });
            panel.Children.Add(_password);
            panel.Children.Add(_go);
            panel.Children.Add(_error);
            Content = panel;
            if (rows.Count == 0) { _error.Text = "لا يوجد موظفون متاحون. اتصل بالإنترنت أو راجع صاحب المحل."; _go.IsEnabled = false; }
            _go.Click += Go_Click;
        }

        private async void Go_Click(object sender, RoutedEventArgs e)
        {
            var row = _people.SelectedItem as Row;
            if (row == null) return;
            _go.IsEnabled = false; _error.Text = "";
            var typedPassword = _password.Password;
            var res = await _manager.SignInAsync(_merchantId, row.Member, typedPassword);
            _password.Clear();
            if (res.Ok && !_manager.NeedsNewPassword) { DialogResult = true; return; }
            if (res.Ok)
            {
                // The one-time password was right: they must set their own before anything else.
                var oneTime = typedPassword;
                var next = new StaffNewPasswordDialog(_manager, _merchantId, oneTime) { Owner = this };
                if (next.ShowDialog() == true) { DialogResult = true; return; }
                _manager.SignOut();
                _error.Text = "لم يتم تغيير كلمة المرور. سجّل الدخول من جديد.";
                _go.IsEnabled = true;
                return;
            }
            switch (res.Outcome)
            {
                case StaffLoginOutcome.TooManyAttempts: _error.Text = "محاولات كثيرة. انتظر قليلا ثم حاول مرة أخرى."; break;
                case StaffLoginOutcome.Network:
                    // The roster on this PC already knows who works here and the sealed
                    // verifier can prove a password with no network. Telling the cashier to
                    // find a connection was a refusal nobody at the till could clear, on a
                    // machine holding everything needed to answer it.
                    var off = _offline == null ? null : _offline(row.Member.Username, typedPassword);
                    if (off != null && off.Ok)
                    {
                        _manager.BeginOfflineSession(off.Session);
                        DialogResult = true;
                        return;
                    }
                    _error.Text = OfflineRefusal(off);
                    break;
                case StaffLoginOutcome.NotDeployed:
                case StaffLoginOutcome.Unavailable:
                case StaffLoginOutcome.BadResponse: _error.Text = "الخدمة غير متاحة الآن. حاول لاحقا."; break;
                default: _error.Text = "الاسم أو كلمة المرور غير صحيحة."; break;
            }
            _go.IsEnabled = true;
        }

        /// <summary>
        /// What to say when the offline path also refuses. NoVerifier and WrongPassword give the
        /// same sentence on purpose, exactly as the Core does: "this person has never signed in
        /// on this PC" is information about the shop, not about whoever is typing.
        /// </summary>
        private static string OfflineRefusal(OfflineSignInResult off)
        {
            if (off == null) return "لا يوجد اتصال بالإنترنت، ولا يوجد مسار دخول بلا اتصال على هذا الكمبيوتر.";
            switch (off.Outcome)
            {
                case OfflineSignInOutcome.StoreUnavailable:
                    return "ملف كلمات المرور المحفوظ على هذا الكمبيوتر لا يمكن قراءته. أرسله للدعم قبل تسجيل دخول الموظفين.";
                case OfflineSignInOutcome.NotOnRoster:
                    return "هذا الاسم غير موجود في قائمة الموظفين المحفوظة على هذا الكمبيوتر.";
                case OfflineSignInOutcome.NoVerifier:
                case OfflineSignInOutcome.WrongPassword:
                    return "لا يوجد اتصال بالإنترنت، والاسم أو كلمة المرور غير صحيحة.";
                default:
                    return "لا يوجد اتصال بالإنترنت. حاول مرة أخرى عند عودة الاتصال.";
            }
        }
    }
}
