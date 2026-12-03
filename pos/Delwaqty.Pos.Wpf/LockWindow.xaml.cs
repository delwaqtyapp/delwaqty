using System;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Media;
using Delwaqty.Pos.Core.Licensing;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// The lock screen (approved mockup, Dec 3 2026), in two states:
    ///
    ///  - the till has to reach the server before it sells (offline limit, or a
    ///    clock that was moved backwards) - the gold bar and a renew/sync pair;
    ///  - the account was paused by the admin - the same card, the gold bar
    ///    replaced by the reason and who paused it, and no renew button, because
    ///    renewing is not what un-pauses an account. The cashier is told the
    ///    program opens by itself when the admin turns the account back on.
    ///
    /// Nothing here decides anything: the caller supplies the reason, the
    /// support number, the last successful sync, the pause details, and the
    /// actions themselves. Colours are the shared ThemeManager keys, so the
    /// screen follows the same day/night choice as the main window.
    /// </summary>
    public partial class LockWindow : Window
    {
        /// <summary>Runs one sync attempt; true when the till may open again.</summary>
        public Func<Task<bool>> SyncAsync;

        /// <summary>What the primary button does when the subscription ended.</summary>
        public Action RenewAction;

        /// <summary>What the primary button does when the admin paused the account.</summary>
        public Action SupportAction;

        private readonly string _reason;
        private readonly string _support;
        private readonly TimeSpan? _sinceSync;
        private readonly int _hardStopDays;
        private readonly LockPausedInfo _paused;
        private readonly string _shop;
        private readonly string _device;
        private readonly int _daysLeft;

        public LockWindow() : this(null, null, null, 0, null, null, null, 0) { }

        /// <summary>The server-clock / offline stop, unchanged for existing callers.</summary>
        /// <param name="hardStopDays">
        /// offline_hard_stop_days from the server catalog; 0 when it never
        /// loaded, and the copy then says "a while" instead of a number (#1382).
        /// </param>
        public LockWindow(string reason, string supportPhone, TimeSpan? sinceSync, int hardStopDays)
            : this(reason, supportPhone, sinceSync, hardStopDays, null, null, null, 0) { }

        /// <param name="paused">
        /// Non-null switches the card to the paused-by-admin state. Pass the
        /// server's own reason, name and time; leave it null for a stopped till.
        /// </param>
        public LockWindow(string reason, string supportPhone, TimeSpan? sinceSync, int hardStopDays,
                          LockPausedInfo paused, string shopName, string deviceName, int daysLeft)
        {
            InitializeComponent();
            _reason = reason;
            _support = supportPhone;
            _sinceSync = sinceSync;
            _hardStopDays = hardStopDays;
            _paused = paused;
            _shop = shopName;
            _device = deviceName;
            _daysLeft = daysLeft;
            Apply();
        }

        private static int? AppsUseLightTheme()
        {
            try
            {
                var value = Microsoft.Win32.Registry.GetValue(
                    @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                    "AppsUseLightTheme", null);
                return value is int ? (int)value : (int?)null;
            }
            catch
            {
                return null; // Windows 7 or a locked-down profile: the brand look
            }
        }

        private bool Paused { get { return _paused != null; } }

        private void Apply()
        {
            // The shared brushes; the lock can open before the main window has
            // ever been shown, so make sure they are on this window too.
            ThemeManager.Apply(this, ThemeManager.IsDay);

            Heading.Text = Paused ? LockCopy.PausedTitle : LockCopy.Title;
            SubText.Text = Paused ? LockCopy.PausedSub : LockCopy.Sub + "\n" + LockCopy.NothingLost;

            AccountChip.Text = "الحساب: " + (string.IsNullOrEmpty(_shop) ? "—" : _shop);
            DeviceChip.Text = "الجهاز: " + (string.IsNullOrEmpty(_device) ? "—" : _device);
            Chips.Visibility = string.IsNullOrEmpty(_shop) && string.IsNullOrEmpty(_device)
                ? Visibility.Collapsed : Visibility.Visible;

            GoldBarBox.Visibility = Paused ? Visibility.Collapsed : Visibility.Visible;
            PausedBox.Visibility = Paused ? Visibility.Visible : Visibility.Collapsed;

            if (Paused)
            {
                PausedReasonText.Text = "السبب: " + (string.IsNullOrEmpty(_paused.Reason) ? "إيقاف مؤقت" : _paused.Reason);
                PausedWhoText.Text = LockCopy.PausedWho(_paused.By, _paused.At);
                ReasonText.Visibility = Visibility.Collapsed;
                PrimaryLabel.Text = LockCopy.PausedPrimary;
                NoteText.Text = LockCopy.PausedNote;
            }
            else
            {
                GoldBarLabel.Text = "المدة المتبقية";
                var days = _daysLeft < 0 ? 0 : _daysLeft;
                GoldBarNumber.Text = days.ToString();
                GoldBarUnit.Text = days == 1 ? "يوم" : days == 2 ? "يومين" : "يوم";
                ReasonText.Text = "السبب: " + LockCopy.Reason(_reason, _hardStopDays);
                ReasonText.Visibility = Visibility.Visible;
                PrimaryLabel.Text = LockCopy.Renew;
                NoteText.Text = LockCopy.NothingKept;
            }

            SyncLabel.Text = Paused ? LockCopy.SyncShort : LockCopy.Button;
            LastSyncText.Text = LockCopy.LastSync(_sinceSync);
        }

        private async void Sync_Click(object sender, RoutedEventArgs e)
        {
            if (SyncAsync == null)
            {
                DialogResult = false;
                return;
            }
            SyncButton.IsEnabled = false;
            FailureText.Visibility = Visibility.Collapsed;
            SyncLabel.Text = "بنحاول نتصل…";
            try
            {
                if (await SyncAsync())
                {
                    DialogResult = true;
                    return;
                }
            }
            catch
            {
                // the attempt itself never decides anything; the caller's
                // answer does, and a throw is a failed attempt.
            }
            finally
            {
                SyncButton.IsEnabled = true;
                SyncLabel.Text = Paused ? LockCopy.SyncShort : LockCopy.Button;
            }
            FailureText.Text = Paused ? LockCopy.StillPaused : LockCopy.StillBlocked;
            FailureText.Visibility = Visibility.Visible;
        }

        private void Primary_Click(object sender, RoutedEventArgs e)
        {
            // Renewing is not what un-pauses an account, so the paused card has
            // no renew path; it opens support instead.
            var action = Paused ? SupportAction : RenewAction;
            if (action != null) action();
            else DialogResult = false;
        }
    }
}
