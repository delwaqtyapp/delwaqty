using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Input;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Create-my-shop at signup (gap 2). A cashier account whose owner has no
    /// merchant is a standalone buyer: the till sells on the device and uploads
    /// nothing. This asks for the two things the platform needs - the shop name
    /// (it is what the receipt prints) and its type - calls cashier_create_shop,
    /// and lets the caller re-resolve the shop.
    ///
    /// "بعدين" is a real choice, not a dead end: the till still opens, the badge
    /// says it is not linked, and the same screen comes back next launch. Nothing
    /// here can block a sale.
    /// </summary>
    public partial class CreateShopWindow : Window
    {
        private readonly AccountContext _accounts;
        private bool _busy;

        /// <summary>
        /// The shop id cashier_create_shop answered with. The caller uses THIS instead
        /// of resolving again: resolve_my_merchant returns nothing for a provider-role
        /// account, so a re-resolve would leave a shop that exists unresolvable and the
        /// till silently local-only.
        /// </summary>
        public string CreatedShopId { get; private set; }

        public CreateShopWindow(AccountContext accounts)
        {
            InitializeComponent();
            // Shared brushes, so the screen matches whatever the till is showing.
            ThemeManager.InitForStartup();
            _accounts = accounts;
            // A request in flight must not be abandoned by the title-bar X or Alt+F4:
            // ShowDialog would return, and the completion below would set DialogResult
            // on a closed window, which throws on the UI thread and takes the till down.
            Closing += (s, e) => { if (_busy) e.Cancel = true; };
            TypeBox.ItemsSource = ShopTypes;
            TypeBox.SelectedIndex = 0;
            NameBox.Focus();
        }

        /// <summary>The shop types the cashier is sold for; the server maps anything
        /// else to 'general'. Value = merchants.type, label = what the shop reads.</summary>
        public sealed class ShopType
        {
            public string Value { get; set; }
            public string Label { get; set; }
            public override string ToString() { return Label; }
        }

        private static readonly List<ShopType> ShopTypes = new List<ShopType>
        {
            new ShopType { Value = "grocery", Label = "بقالة" },
            new ShopType { Value = "supermarket", Label = "سوبر ماركت" },
            new ShopType { Value = "restaurant", Label = "مطعم" },
            new ShopType { Value = "cafe", Label = "كافيه" },
            new ShopType { Value = "bakery", Label = "مخبز" },
            new ShopType { Value = "sweets", Label = "حلواني" },
            new ShopType { Value = "butcher", Label = "جزارة" },
            new ShopType { Value = "vegetables", Label = "خضار وفاكهة" },
            new ShopType { Value = "dairy", Label = "ألبان" },
            new ShopType { Value = "spices", Label = "عطارة" },
            new ShopType { Value = "juice_shop", Label = "عصير" },
            new ShopType { Value = "general", Label = "محل عام" },
            new ShopType { Value = "other", Label = "حاجة تانية" },
        };

        private async void Create_Click(object sender, RoutedEventArgs e)
        {
            if (_busy) return;
            var name = (NameBox.Text ?? "").Trim();
            if (name.Length < 2)
            {
                MessageText.Text = "اكتب اسم المتجر (حرفين على الأقل).";
                NameBox.Focus();
                return;
            }
            var type = TypeBox.SelectedItem as ShopType;
            _busy = true;
            CreateButton.IsEnabled = false;
            LaterButton.IsEnabled = false;
            MessageText.Text = "بنجهّز متجرك…";
            string error;
            try
            {
                var made = await _accounts.CreateShopAsync(name, type == null ? "general" : type.Value);
                CreatedShopId = made == null ? null : made.ShopId;
                error = made == null ? "UNEXPECTED_ANSWER" : made.Error;
            }
            catch (Exception ex)
            {
                error = ex.Message;
            }
            finally
            {
                _busy = false;
                CreateButton.IsEnabled = true;
                LaterButton.IsEnabled = true;
            }
            if (error == null)
            {
                DialogResult = true;
                Close();
                return;
            }
            MessageText.Text = Explain(error);
        }

        /// <summary>What the shop reads when the server said no. The technical
        /// reason goes to the caller's log, not to the shop owner.</summary>
        private static string Explain(string reason)
        {
            if (string.IsNullOrEmpty(reason)) return "تعذر إنشاء المتجر. جرّب تاني.";
            if (reason.IndexOf("NAME_REQUIRED", StringComparison.Ordinal) >= 0)
                return "اكتب اسم المتجر (حرفين على الأقل).";
            if (reason.IndexOf("ACCOUNT_NOT_ACTIVE", StringComparison.Ordinal) >= 0)
                return "الحساب مش مفعّل. كلّم الدعم.";
            return "تعذر إنشاء المتجر. اتأكد إن النت شغال وجرّب تاني، أو اضغط «بعدين».";
        }

        private void Later_Click(object sender, RoutedEventArgs e)
        {
            DialogResult = false;
            Close();
        }

        private void NameBox_KeyDown(object sender, KeyEventArgs e)
        {
            if (e.Key == Key.Enter) { Create_Click(sender, e); }
        }
    }
}
