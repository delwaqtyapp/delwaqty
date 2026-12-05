using System;
using System.Net.Http;
using System.Threading.Tasks;
using System.Windows;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sales;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>Retail item entry. Online only (products table write); the
    /// new product lands in the local cache immediately on success.</summary>
    public partial class AddProductDialog : Window
    {
        private readonly ProductCreator _creator;
        private readonly RetailCatalogCache _cache;
        public string CreatedProductId { get; private set; }

        private readonly Func<Task<bool>> _ensureSession;

        public AddProductDialog(ProductCreator creator, RetailCatalogCache cache, Func<Task<bool>> ensureSession = null)
        {
            _ensureSession = ensureSession;
            InitializeComponent();
            // Shared brushes, so the dialog matches whatever the till is showing.
            ThemeManager.InitForStartup();
            _creator = creator;
            _cache = cache;
        }

        private async void Save_Click(object sender, RoutedEventArgs e)
        {
            decimal price;
            int stock;
            if (!decimal.TryParse(PriceBox.Text, out price) || price < 0)
            {
                MessageBox.Show(this, "أدخل سعراً صحيحاً", "إضافة صنف",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            if (!int.TryParse(StockBox.Text, out stock) || stock < 0) stock = 0;
            try
            {
                // The token is only loaded by sync; load/refresh it here too,
                // otherwise the write goes out unauthenticated and is refused.
                // A session is needed for the SERVER write, not for the item. With
                // no connection the item is created on this device below and
                // uploaded later, so a failed session check must not close the
                // dialog on a cashier who is standing at the counter. If the
                // session is the real problem the write comes back 401 and says so.
                if (_ensureSession != null) await _ensureSession();
                CreatedProductId = await _creator.CreateAsync(_cache,
                    NameEnBox.Text, NameArBox.Text, price, stock, BarcodeBox.Text);
                if (Delwaqty.Pos.Core.Sales.ProductCreator.IsLocalId(CreatedProductId))
                {
                    MessageBox.Show(this, _creator.LocalOnly
                            ? "تم حفظ الصنف على الجهاز. هيظهر في متجرك بعد ما تنشئ المتجر، وتقدر تبيعه من دلوقتي."
                            : "تم حفظ الصنف على الجهاز. هيترفع لمتجرك أول ما الإنترنت يشتغل، وتقدر تبيعه من دلوقتي.",
                        "إضافة صنف", MessageBoxButton.OK, MessageBoxImage.Information);
                }
                DialogResult = true;
                Close();
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, Explain(ex), "إضافة صنف",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        }

        /// <summary>Say the REAL reason, not always "needs internet".</summary>
        internal static string Explain(Exception ex)
        {
            var m = ex.Message ?? "";
            if (ex is HttpRequestException || ex is TaskCanceledException)
                return "تعذر الاتصال بالخادم. تأكد من الإنترنت وحاول مرة أخرى.";
            if (m.Contains(" 401") || m.Contains("JWT"))
                return "انتهت جلسة الدخول. اضغط \"تسجيل الدخول من جديد\" ثم أعد المحاولة.";
            if (m.Contains(" 403") || m.Contains("42501") || m.Contains("row-level security"))
                return "هذا الحساب لا يملك صلاحية إضافة أصناف لهذا المتجر. سجّل الدخول بحساب صاحب المتجر.";
            if (m.Contains("23505") || m.Contains("duplicate"))
                return "هذا الباركود مسجل لصنف آخر في متجرك.";
            return "تعذر حفظ الصنف. التفاصيل: " + m;
        }

        private void Cancel_Click(object sender, RoutedEventArgs e) { DialogResult = false; Close(); }
    }
}
