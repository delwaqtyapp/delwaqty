using System;
using System.Net.Http;
using System.Threading.Tasks;
using System.Windows;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Text;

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
            decimal? stock;
            // The price is typed here, and it is read the way the till prints money: invariant.
            // "12.50" on a comma-decimal Windows used to save as 1250.
            if (!MoneyText.TryParse(PriceBox.Text, out price) || price < 0)
            {
                MessageBox.Show(this, "أدخل سعراً صحيحاً بالأرقام بنقطة عشرية (مثال: 12.50)", "إضافة صنف",
                    MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            // A blank box means "I do not track this item", never zero: products.stock_quantity
            // NULL is untracked (always sellable), while 0 is a tracked empty shelf the till
            // refuses to sell - a number nobody entered. Only something TYPED that is not a count
            // is refused, so a service or a made-to-order item can be added without inventing one.
            var stockText = (StockBox.Text ?? "").Trim();
            if (stockText.Length == 0) stock = null;
            else
            {
                int typed;
                if (!int.TryParse(stockText, out typed) || typed < 0)
                {
                    MessageBox.Show(this,
                        "خانة الرصيد فيها \"" + stockText + "\" وده مش عدد. اكتب رقم صفر أو أكتر، " +
                        "أو سيبها فاضية لو الصنف ده مش بتتبع مخزونه.",
                        "إضافة صنف", MessageBoxButton.OK, MessageBoxImage.Warning);
                    return;
                }
                stock = typed;
            }
            try
            {
                // The token is only loaded by sync; load/refresh it here too,
                // otherwise the write goes out unauthenticated and is refused.
                if (_ensureSession != null && !await _ensureSession())
                {
                    MessageBox.Show(this,
                        "انتهت جلسة الدخول. اضغط زر \"تسجيل الدخول من جديد\" أعلى الشاشة ثم أعد المحاولة.",
                        "إضافة صنف", MessageBoxButton.OK, MessageBoxImage.Warning);
                    return;
                }
                CreatedProductId = await _creator.CreateAsync(_cache,
                    NameEnBox.Text, NameArBox.Text, price, stock, BarcodeBox.Text,
                    declaredMedicine: MedicineCheck.IsChecked == true);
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
            if (ex is MedicineSaleRefusedException) return ex.Message;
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
