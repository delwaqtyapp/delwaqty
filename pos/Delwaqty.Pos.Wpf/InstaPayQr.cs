using System;
using System.IO;
using System.Windows;
using System.Windows.Media.Imaging;
using Delwaqty.Pos.Core.Sales;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Shows the shop's own InstaPay QR to the customer, on the till screen or on a
    /// second screen, and never on paper (owner decision, Dec 3 17:53: delivery orders
    /// carry the receipt, and a printed QR would let the customer pay the shop
    /// directly). The picture is the one the merchant uploaded, cached locally, so it
    /// works with no connection.
    /// </summary>
    public static class InstaPayQr
    {
        /// <summary>
        /// True when this till has the shop's QR picture cached. The file only exists once
        /// the merchant uploaded a QR (669), so the file itself is the answer.
        /// </summary>
        public static bool IsAvailable(string dataDir)
        {
            try { return File.Exists(ReceiptAssets.QrPath(dataDir)); }
            catch { return false; }
        }

        /// <summary>Open the QR full screen. Says so plainly when there is nothing to show. The amount is the current sale total (R4-C06); the window hides the amount line when the cart is empty (amount &lt;= 0).</summary>
        public static void Show(Window owner, string dataDir, decimal amount = 0)
        {
            var path = ReceiptAssets.QrPath(dataDir);
            if (!File.Exists(path))
            {
                MessageBox.Show(owner,
                    "لا يوجد كود إنستاباي محفوظ على هذا الجهاز.\nارفع صورة الكود من إعدادات الكاشير أولاً.",
                    "كود إنستاباي", MessageBoxButton.OK, MessageBoxImage.Information);
                return;
            }
            try
            {
                var bmp = new BitmapImage();
                bmp.BeginInit();
                bmp.CacheOption = BitmapCacheOption.OnLoad;
                bmp.UriSource = new Uri(path, UriKind.Absolute);
                bmp.EndInit();
                bmp.Freeze();

                var win = new InstaPayQrWindow(bmp, StoreName(dataDir), amount) { Owner = owner };
                var target = SecondScreen(owner);
                if (target != null) win.UseScreen(target);
                win.ShowDialog();
            }
            catch (Exception ex)
            {
                MessageBox.Show(owner, "تعذر عرض الكود: " + ex.Message, "كود إنستاباي",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }

        /// <summary>
        /// The screen to show the customer when the till has more than one: any screen
        /// other than the one the till is on. Null means show it on the till's own screen.
        /// </summary>
        private static System.Windows.Forms.Screen SecondScreen(Window owner)
        {
            try
            {
                var all = System.Windows.Forms.Screen.AllScreens;
                if (all == null || all.Length < 2) return null;
                var here = System.Windows.Forms.Screen.FromHandle(
                    new System.Windows.Interop.WindowInteropHelper(owner).Handle);
                foreach (var screen in all)
                    if (!ReferenceEquals(screen, here) && screen.Bounds != here.Bounds) return screen;
                foreach (var screen in all)
                    if (!screen.Primary) return screen;
                return null;
            }
            catch { return null; }
        }

        private static string StoreName(string dataDir)
        {
            var profile = ReceiptProfile.Load(dataDir);
            return profile == null ? null : profile.StoreName;
        }
    }
}
