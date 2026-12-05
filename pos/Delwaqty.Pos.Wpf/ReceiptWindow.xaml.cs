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
        private readonly Delwaqty.Pos.Core.Sales.HeaderKind _header;
        private const string DelwaqtyLogoUri = "pack://application:,,,/Assets/delwaqty-logo.png";

        /// <param name="logoPath">The cached store logo, or null. The InstaPay QR never
        /// goes on paper (owner decision, Dec 3 17:53): delivery orders travel with the
        /// receipt, and a printed QR would let the customer pay the shop directly.</param>
        public ReceiptWindow(string receiptText, string customerPhone, string logoPath = null,
                             Delwaqty.Pos.Core.Sales.HeaderKind header = Delwaqty.Pos.Core.Sales.HeaderKind.Own)
        {
            InitializeComponent();
            _receipt = receiptText;
            _customerPhone = customerPhone;
            _logoPath = logoPath;
            _header = header;
            ReceiptText.Text = receiptText;

            var logo = HeaderImage();
            if (_header == Delwaqty.Pos.Core.Sales.HeaderKind.None)
            {
                // No image: the shop name alone, larger, on the first line.
                string first, rest;
                Delwaqty.Pos.Core.Sales.ReceiptHeader.SplitFirstLine(receiptText, out first, out rest);
                ReceiptText.Text = rest;
                var parent = (Panel)ReceiptText.Parent;
                parent.Children.Insert(parent.Children.IndexOf(ReceiptText), new TextBlock
                {
                    Text = first,
                    FontFamily = new FontFamily("Courier New"),
                    FontSize = 24,
                    FontWeight = FontWeights.Bold,
                    TextAlignment = TextAlignment.Center,
                    TextWrapping = TextWrapping.Wrap,
                    FlowDirection = FlowDirection.RightToLeft,
                    Margin = new Thickness(0, 0, 0, 6),
                });
            }
            if (logo != null)
            {
                PreviewLogo.Source = logo;
                PreviewLogo.Visibility = Visibility.Visible;
            }
        }

        private void Print_Click(object sender, RoutedEventArgs e)
        {
            PrintReceipt();
        }

        /// <summary>
        /// No print dialog on the sale path: the printer was chosen once and is
        /// remembered, and the paper is the 80mm roll. The dialog only comes back
        /// when this device has no printer saved, or the saved one is gone.
        /// </summary>
        private void PrintReceipt()
        {
            string error;
            var outcome = ReceiptPrinter.Print(this, BuildPaper, "Delwaqty Cashier receipt", out error);
            if (outcome == PrintOutcome.Failed)
            {
                MessageBox.Show(this, "تعذرت الطباعة: " + error, "الإيصال",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }

        /// <summary>Change the printer between sales, not in the middle of one.</summary>
        private void Printer_Click(object sender, RoutedEventArgs e)
        {
            if (ReceiptPrinter.Choose(this))
            {
                MessageBox.Show(this, "تم اختيار الطابعة: " + ReceiptPrinter.SavedName(), "الطابعة",
                    MessageBoxButton.OK, MessageBoxImage.Information);
            }
        }

        /// <summary>
        /// What the printer gets: the store logo (when the shop has one) above the same
        /// 42-column text the screen shows. Nothing is drawn that the text does not say.
        /// </summary>
        private FrameworkElement BuildPaper(double printableWidth)
        {
            // Width on a WPF element excludes its margin, so both sides come off the
            // page first; the extra 2 DIP is slack for the last column's rounding.
            var available = Math.Max(120.0, printableWidth - 18);
            var panel = new StackPanel
            {
                Margin = new Thickness(8),
                Width = available,
                HorizontalAlignment = HorizontalAlignment.Center,
            };

            var logo = HeaderImage();
            string firstLine = null, restText = _receipt;
            if (_header == Delwaqty.Pos.Core.Sales.HeaderKind.None)
                Delwaqty.Pos.Core.Sales.ReceiptHeader.SplitFirstLine(_receipt, out firstLine, out restText);
            if (firstLine != null)
            {
                panel.Children.Add(new TextBlock
                {
                    Text = firstLine,
                    FontFamily = new FontFamily("Courier New"),
                    FontSize = 22,
                    FontWeight = FontWeights.Bold,
                    TextAlignment = TextAlignment.Center,
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(0, 0, 0, 6),
                });
            }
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
                Text = restText,
                FontFamily = new FontFamily("Courier New"),
                FontSize = FittedFontSize(available, restText),
            });

            panel.Measure(new Size(printableWidth, double.PositiveInfinity));
            panel.Arrange(new Rect(panel.DesiredSize));
            return panel;
        }

        /// <summary>
        /// The size at which ReceiptBuilder's 42 columns fit the paper. 13pt overflows a
        /// 72mm printable area and every line wraps, which is what made a printed receipt
        /// hard to read next to the screen. Measured once at 100pt, then scaled.
        /// </summary>
        private double FittedFontSize(double available, string receiptText)
        {
            const double probe = 100.0;
            var family = new FontFamily("Courier New");
            var typeface = new Typeface(family, FontStyles.Normal, FontWeights.Normal, FontStretches.Normal);
            var pixelsPerDip = VisualTreeHelper.GetDpi(this).PixelsPerDip;
            double measured = 0;
            try
            {
                // The widest RENDERED line, not the line with the most characters. A
                // combining mark or an Arabic diacritic adds a UTF-16 code unit and no
                // width, so the longest string can be narrower than another line; the
                // font was fitted to that one and the real widest line then ran past
                // the printable area on a 72mm roll.
                foreach (var line in LinesToMeasure(receiptText))
                {
                    var text = new FormattedText(
                        line,
                        System.Globalization.CultureInfo.InvariantCulture,
                        FlowDirection.LeftToRight,
                        typeface,
                        probe,
                        Brushes.Black,
                        pixelsPerDip);
                    var width = text.WidthIncludingTrailingWhitespace;
                    if (width > measured) measured = width;
                }
            }
            catch
            {
                measured = 0;
            }
            if (measured <= 0)
                measured = LongestLine(receiptText).Length * 0.6 * probe;
            return Delwaqty.Pos.Core.Printing.RollPaper.FitFontSize(available, measured, probe, 13.0);
        }

        /// <summary>Every line the paper has to hold. Empty text falls back to a
        /// 42-column row so the size stays sane.</summary>
        private static System.Collections.Generic.IEnumerable<string> LinesToMeasure(string text)
        {
            if (string.IsNullOrEmpty(text))
            {
                yield return new string('0', Delwaqty.Pos.Core.Sales.ReceiptBuilder.Width);
                yield break;
            }
            foreach (var line in text.Split('\n'))
                yield return line.TrimEnd('\r');
        }

        /// <summary>The widest line the paper has to hold. Empty text falls back to a
        /// 42-column row so the size stays sane.</summary>
        private static string LongestLine(string text)
        {
            var longest = "";
            if (!string.IsNullOrEmpty(text))
            {
                foreach (var line in text.Split('\n'))
                {
                    var trimmed = line.TrimEnd('\r');
                    if (trimmed.Length > longest.Length) longest = trimmed;
                }
            }
            if (longest.Length == 0)
                longest = new string('0', Delwaqty.Pos.Core.Sales.ReceiptBuilder.Width);
            return longest;
        }

        /// <summary>The header picture for the chosen mode: same slot and size for both logos, none for 'none'.</summary>
        private BitmapImage HeaderImage()
        {
            switch (_header)
            {
                case Delwaqty.Pos.Core.Sales.HeaderKind.None: return null;
                case Delwaqty.Pos.Core.Sales.HeaderKind.Delwaqty:
                    try
                    {
                        var bmp = new BitmapImage();
                        bmp.BeginInit();
                        bmp.CacheOption = BitmapCacheOption.OnLoad;
                        bmp.UriSource = new Uri(DelwaqtyLogoUri, UriKind.Absolute);
                        bmp.EndInit();
                        bmp.Freeze();
                        return bmp;
                    }
                    catch { return null; }
                default: return TryLoad(_logoPath);
            }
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
