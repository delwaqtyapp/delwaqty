using System;
using System.Windows;
using System.Windows.Controls;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// The settings tab body (approved mockup, Dec 3 2026), as its own control so
    /// one owner per file.
    ///
    /// The theme is not this control's to keep: it reads ThemeManager.Mode and
    /// calls ThemeManager.SetMode, exactly like the header button, so the two can
    /// never disagree. The digits style is raised as an event, because the till
    /// persists it and every screen and the receipt read it from one place.
    ///
    /// Wiring for team 1, in MainWindow.xaml:
    ///     <local:SettingsTab x:Name="SettingsTab" Grid.Row="..." />
    /// and where the window fills it in:
    ///     SettingsTab.SetDevice("كاشير 1 — الفرع الرئيسي", "DEV-7F3A-21C9 · الإصدار 1.0.9");
    ///     SettingsTab.SetAccount("بقالة النور", "اشتراك سنوي حتى 4 يوليو 2027");
    ///     SettingsTab.SetSync("آخر مزامنة 4:15 م", 0);
    ///     SettingsTab.SetSupport("01555570885");
    ///     SettingsTab.DigitsChanged += (s, style) => SaveDigits(style);   // "latin" | "arabic"
    ///     SettingsTab.SyncRequested += async (s, e) => await SyncNowAsync();
    ///     SettingsTab.RenewRequested += (s, e) => OpenBuyWindow();
    /// </summary>
    public partial class SettingsTab : UserControl
    {
        /// <summary>"latin" (123) or "arabic" (١٢٣). The till persists it.</summary>
        public event EventHandler<string> DigitsChanged;

        public event EventHandler SyncRequested;
        public event EventHandler RenewRequested;

        public SettingsTab()
        {
            InitializeComponent();
            ShowThemeChoice(ThemeManager.Mode);
            ShowDigitsChoice("latin"); // the owner's default until the till says otherwise
        }

        public void SetDevice(string name, string idAndVersion)
        {
            DeviceText.Text = string.IsNullOrWhiteSpace(name) ? "—" : name.Trim();
            DeviceIdText.Text = string.IsNullOrWhiteSpace(idAndVersion) ? "—" : idAndVersion.Trim();
        }

        public void SetAccount(string shop, string subscription)
        {
            ShopText.Text = string.IsNullOrWhiteSpace(shop) ? "—" : shop.Trim();
            SubscriptionText.Text = string.IsNullOrWhiteSpace(subscription) ? "—" : subscription.Trim();
        }

        public void SetSync(string lastSync, int pending)
        {
            LastSyncText.Text = "آخر مزامنة: " + (string.IsNullOrWhiteSpace(lastSync) ? "—" : lastSync.Trim());
            PendingText.Text = "عمليات في الانتظار: " + pending;
        }

        public void SetSupport(string phone)
        {
            SupportText.Text = string.IsNullOrWhiteSpace(phone) ? "—" : phone.Trim();
        }

        /// <summary>Shows which digits style the till is actually using.</summary>
        public void ShowDigitsChoice(string style)
        {
            bool arabic = string.Equals(style, "arabic", StringComparison.OrdinalIgnoreCase);
            MarkChosen(LatinButton, !arabic);
            MarkChosen(ArabicIndicButton, arabic);
        }

        private void Theme_Click(object sender, RoutedEventArgs e)
        {
            var button = sender as Button;
            if (button == null) return;
            var tag = button.Tag as string ?? "auto";
            ThemeManager.SetMode(
                tag == "day" ? ThemeMode.Day :
                tag == "night" ? ThemeMode.Night : ThemeMode.Auto);
            ShowThemeChoice(ThemeManager.Mode);
        }

        private void ShowThemeChoice(ThemeMode mode)
        {
            MarkChosen(AutoButton, mode == ThemeMode.Auto);
            MarkChosen(DayButton, mode == ThemeMode.Day);
            MarkChosen(NightButton, mode == ThemeMode.Night);
        }

        /// <summary>The chosen option is the only gold one, so the screen answers "what is set" without reading.</summary>
        private static void MarkChosen(Button button, bool chosen)
        {
            if (chosen)
            {
                button.SetResourceReference(Control.BackgroundProperty, "GoldBar");
                button.Foreground = (System.Windows.Media.Brush)
                    new System.Windows.Media.BrushConverter().ConvertFromString("#2A1560");
                button.SetResourceReference(Control.BorderBrushProperty, "GoldText");
            }
            else
            {
                button.SetResourceReference(Control.BackgroundProperty, "TileBg");
                button.SetResourceReference(Control.ForegroundProperty, "TextMain");
                button.SetResourceReference(Control.BorderBrushProperty, "TileBorder");
            }
        }

        private void Digits_Click(object sender, RoutedEventArgs e)
        {
            var button = sender as Button;
            if (button == null) return;
            var style = (button.Tag as string) == "arabic" ? "arabic" : "latin";
            ShowDigitsChoice(style);
            var handler = DigitsChanged;
            if (handler != null) handler(this, style);
        }

        private void Sync_Click(object sender, RoutedEventArgs e)
        {
            var handler = SyncRequested;
            if (handler != null) handler(this, EventArgs.Empty);
        }

        private void Renew_Click(object sender, RoutedEventArgs e)
        {
            var handler = RenewRequested;
            if (handler != null) handler(this, EventArgs.Empty);
        }
    }
}
