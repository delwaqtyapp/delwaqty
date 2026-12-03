using System;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Delwaqty.Pos.Wpf
{
    public partial class ReceiptWindow : Window
    {
        private readonly string _receipt;
        private readonly string _customerPhone;
        private readonly string _logoPath;

        /// <param name="logoPath">The cached store logo, or null. The InstaPay QR never
        /// goes on paper (owner decision, Dec 3 17:53): delivery orders travel with the
        /// receipt, and a printed QR would let the customer pay the shop directly.</param>
        public ReceiptWindow(string receiptText, string customerPhone, string logoPath = null)
        {
            InitializeComponent();
            _receipt = receiptText;
            _customerPhone = customerPhone;
            _logoPath = logoPath;
            ReceiptText.Text = receiptText;

            var logo = TryLoad(_logoPath);
            if (logo != null)
            {
                PreviewLogo.Source = logo;
                PreviewLogo.Visibility = Visibility.Visible;
            }
        }

        private void Print_Click(object sender, RoutedEventArgs e)
        {
            try
            {
                var dlg = new PrintDialog();
                if (dlg.ShowDialog() != true) return;
                dlg.PrintVisual(BuildPaper(dlg.PrintableAreaWidth), "Delwaqty Cashier receipt");
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, "تعذرت الطباعة: " + ex.Message, "الإيصال",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }

        /// <summary>
        /// What the printer gets: the store logo (when the shop has one) above the same
        /// 42-column text the screen shows. Nothing is drawn that the text does not say.
        /// </summary>
        private FrameworkElement BuildPaper(double printableWidth)
        {
            var panel = new StackPanel { Margin = new Thickness(8), Width = printableWidth };

            var logo = TryLoad(_logoPath);
            if (logo != null)
            {
                panel.Children.Add(new Image
                {
                    Source = logo,
                    Width = 150,                       // ~40mm on 203dpi paper
                    Stretch = Stretch.Uniform,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 0, 0, 6),
                });
            }
            panel.Children.Add(new TextBlock
            {
                Text = _receipt,
                FontFamily = new FontFamily("Courier New"),
                FontSize = 13,
            });

            panel.Measure(new Size(printableWidth, double.PositiveInfinity));
            panel.Arrange(new Rect(panel.DesiredSize));
            return panel;
        }

        private static BitmapImage TryLoad(string path)
        {
            try
            {
                if (string.IsNullOrWhiteSpace(path) || !File.Exists(path)) return null;
                var bmp = new BitmapImage();
                bmp.BeginInit();
                bmp.CacheOption = BitmapCacheOption.OnLoad;   // never hold the file open
                bmp.UriSource = new Uri(path, UriKind.Absolute);
                bmp.EndInit();
                bmp.Freeze();
                return bmp;
            }
            catch { return null; }
        }

        private void WhatsApp_Click(object sender, RoutedEventArgs e)
        {
            // wa.me deep link: free, no API. Phone optional; without it the
            // cashier picks the contact in WhatsApp. The message stays text
            // (owner decision): a picture in it would carry the QR to the customer.
            var phone = (_customerPhone ?? "").Trim().TrimStart('+').Replace(" ", "");
            if (phone.StartsWith("01") && phone.Length == 11) phone = "2" + phone; // Egypt
            var url = "https://wa.me/" + phone + "?text=" + Uri.EscapeDataString(_receipt);
            try
            {
                System.Diagnostics.Process.Start(
                    new System.Diagnostics.ProcessStartInfo(url) { UseShellExecute = true });
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, "تعذر فتح واتساب: " + ex.Message, "الإيصال",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }

        private void Close_Click(object sender, RoutedEventArgs e) { Close(); }
    }
}
