using System.Windows;
using System.Windows.Input;
using System.Windows.Media.Imaging;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>The customer-facing QR screen: the shop's own picture, as large as the screen allows.</summary>
    public partial class InstaPayQrWindow : Window
    {
        public InstaPayQrWindow(BitmapImage qr, string storeName)
        {
            InitializeComponent();
            QrImage.Source = qr;
            ShopName.Text = string.IsNullOrWhiteSpace(storeName) ? "" : storeName.Trim();
            ShopName.Visibility = string.IsNullOrWhiteSpace(storeName) ? Visibility.Collapsed : Visibility.Visible;
            MouseDown += (s, e) => Close();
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
