using System.Windows;
using System.Windows.Input;
using System.Windows.Media.Imaging;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>The customer-facing QR screen: the shop's own picture, as large as the screen allows.</summary>
    public partial class InstaPayQrWindow : Window
    {
        private readonly System.Windows.Threading.DispatcherTimer _closeTimer;

        private int _secondsLeft = 120;

        public InstaPayQrWindow(BitmapImage qr, string storeName, decimal amount = 0)
        {
            InitializeComponent();
            QrImage.Source = qr;
            ShopName.Text = string.IsNullOrWhiteSpace(storeName) ? "" : storeName.Trim();
            ShopName.Visibility = string.IsNullOrWhiteSpace(storeName) ? Visibility.Collapsed : Visibility.Visible;
            AmountText.Text = amount > 0 ? amount.ToString("0.##", System.Globalization.CultureInfo.InvariantCulture) + " ج.م" : "";
            AmountText.Visibility = amount > 0 ? Visibility.Visible : Visibility.Collapsed;
            MouseDown += (s, e) => Close();
            _closeTimer = new System.Windows.Threading.DispatcherTimer
            {
                Interval = System.TimeSpan.FromSeconds(1),
            };
            _closeTimer.Tick += (s, e) =>
            {
                _secondsLeft--;
                if (_secondsLeft <= 0)
                {
                    _closeTimer.Stop();
                    Close();
                    return;
                }
                HintText.Text = "يغلق تلقائياً خلال " + _secondsLeft + " ثانية — اضغط Esc أو انقر في أي مكان للإغلاق";
            };
            Closed += (s, e) => _closeTimer.Stop();
            HintText.Text = "يغلق تلقائياً خلال 120 ثانية — اضغط Esc أو انقر في أي مكان للإغلاق";
            _closeTimer.Start();
        }

        /// <summary>Fill the given screen (the customer-facing one) instead of the till's.</summary>
        public void UseScreen(System.Windows.Forms.Screen screen)
        {
            if (screen == null) return;
            WindowState = WindowState.Normal;
            WindowStartupLocation = WindowStartupLocation.Manual;
            var b = screen.Bounds;
            Left = b.Left;
            Top = b.Top;
            Width = b.Width;
            Height = b.Height;
        }

        private void Window_KeyDown(object sender, KeyEventArgs e)
        {
            if (e.Key == Key.Escape) Close();
        }
    }
}
