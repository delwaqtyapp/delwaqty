using System;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Effects;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Theme;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// The lock screen (approved mockup, Dec 3 2026). It is shown when the
    /// clock says the till must reach the server before it sells: past the
    /// offline limit, or a clock that was moved backwards. Dark and light both
    /// exist and follow the Windows app theme; the background is the generated
    /// Cairo scene for that time of day, softened the same way the customer app
    /// softens its own backdrops.
    ///
    /// Nothing here decides anything: the caller supplies the reason, the
    /// support number, the last successful sync, and the sync attempt itself.
    /// </summary>
    public partial class LockWindow : Window
    {
        /// <summary>Runs one sync attempt; true when the till may open again.</summary>
        public Func<Task<bool>> SyncAsync;

        private readonly string _reason;
        private readonly string _support;
        private readonly TimeSpan? _sinceSync;
        private readonly int _hardStopDays;

        public LockWindow() : this(null, null, null, 0) { }

        /// <param name="hardStopDays">
        /// offline_hard_stop_days from the server catalog; 0 when it never
        /// loaded, and the copy then says "a while" instead of a number (#1382).
        /// </param>
        public LockWindow(string reason, string supportPhone, TimeSpan? sinceSync, int hardStopDays)
        {
            InitializeComponent();
            _reason = reason;
            _support = supportPhone;
            _sinceSync = sinceSync;
            _hardStopDays = hardStopDays;
            Apply();
        }

        internal static int? AppsUseLightTheme()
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

        private static Brush B(string hex)
        {
            var b = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex));
            b.Freeze();
            return b;
        }

        private void Apply()
        {
            var theme = WindowsTheme.Resolve(AppsUseLightTheme());
            var light = theme == AppTheme.Light;

            Backdrop.Source = new System.Windows.Media.Imaging.BitmapImage(
                new Uri(light ? "Assets/lock-day.jpg" : "Assets/lock-night.jpg", UriKind.Relative));
            Scrim.Fill = light ? B("#8CFFF8EE") : B("#99120A20");
            Root.Background = light ? B("#FFF7EC") : B("#120A20");

            TitleBar.Background = light ? B("#F2FFFCF6") : B("#D91C0E30");
            TitleBar.BorderBrush = light ? B("#29785A3C") : B("#1AFFFFFF");
            TitleText.Foreground = light ? B("#2B1A44") : B("#F6F0FF");

            Strip.Background = light ? B("#3DD94B55") : B("#73D94B55");
            StripText.Foreground = light ? B("#8F1F2B") : B("#FFFFFF");

            Card.Background = light ? B("#F2FFFFFF") : B("#B8261440");
            Card.BorderBrush = light ? B("#33A07850") : B("#29FFFFFF");
            Card.Effect = new DropShadowEffect
            {
                BlurRadius = 30,
                ShadowDepth = 0,
                Opacity = light ? 0.20 : 0.45,
                Color = Colors.Black,
            };

            Heading.Foreground = light ? B("#2B1A44") : B("#F6F0FF");
            SubText.Foreground = light ? B("#6C5A80") : B("#CDBDE6");

            ReasonBox.Background = light ? B("#19D94B55") : B("#29D94B55");
            ReasonBox.BorderBrush = light ? B("#59D94B55") : B("#6BD94B55");
            ReasonText.Foreground = light ? B("#7A2230") : B("#FFD9DD");

            AlsoBox1.Background = light ? B("#0F785A3C") : B("#0FFFFFFF");
            AlsoBox1.BorderBrush = light ? B("#29785A3C") : B("#24FFFFFF");
            AlsoText1.Foreground = light ? B("#6C5A80") : B("#C2B3D8");

            SyncButton.Background = new LinearGradientBrush(
                (Color)ColorConverter.ConvertFromString("#E8B23A"),
                (Color)ColorConverter.ConvertFromString("#F5D071"), 0);
            SyncButton.Foreground = B("#22103C");

            LastSyncText.Foreground = light ? B("#7B6A8E") : B("#B3A3CC");
            HelpText.Foreground = light ? B("#7B6A8E") : B("#B3A3CC");

            Heading.Text = LockCopy.Title;
            SubText.Text = LockCopy.Sub + "\n" + LockCopy.NothingLost;
            StripText.Text = LockCopy.Strip(_reason, _hardStopDays);
            ReasonText.Text = "السبب: " + LockCopy.Reason(_reason, _hardStopDays);
            AlsoText1.Text = LockCopy.OtherWay(_reason, _hardStopDays);
            SyncLabel.Text = LockCopy.Button;
            LastSyncText.Text = LockCopy.LastSync(_sinceSync);
            HelpText.Text = LockCopy.Help(_support);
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
                SyncLabel.Text = LockCopy.Button;
            }
            FailureText.Text = LockCopy.StillBlocked;
            FailureText.Visibility = Visibility.Visible;
        }
    }
}
