using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using Delwaqty.Pos.Core.Accounts;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Create-my-shop at signup (gap 2). A cashier account whose owner has no
    /// merchant is a standalone buyer: the till sells on the device and uploads
    /// nothing. This asks for the two things the platform needs - the shop name
    /// (it is what the receipt prints) and its type - calls cashier_create_shop,
    /// and lets the caller re-resolve the shop. A shop whose activity is not in
    /// the list writes it instead: cashier_create_shop_with_type_request creates
    /// the shop as 'general' so it can sell, and records the written activity
    /// as a type request for the admin to approve.
    ///
    /// "بعدين" is a real choice, not a dead end: the till still opens, the badge
    /// says it is not linked, and the same screen comes back next launch. Nothing
    /// here can block a sale.
    /// </summary>
    public partial class CreateShopWindow : Window
    {
        private readonly AccountContext _accounts;
        private bool _busy;
        // Set when the shop was created through the type-request path: the
        // window stays open one beat so the owner reads that the request was
        // recorded, and the create button becomes the way out.
        private bool _done;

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
            TypeBox.ItemsSource = ShopTypes.Offered;
            TypeBox.SelectedIndex = 0;
            NameBox.Focus();
        }

        // The type list itself lives in Delwaqty.Pos.Core.Accounts.ShopTypes,
        // pinned by ShopTypesTests. The screen binds ShopTypes.Offered: every
        // cashier type a shop may choose for itself, the pharmacy left out
        // (1355 writes that type from an approved licence, never from a choice
        // made here), then "حاجة تانية".

        private void TypeBox_SelectionChanged(object sender, SelectionChangedEventArgs e)
        {
            var type = TypeBox.SelectedItem as ShopType;
            var asking = type != null && type.IsTypeRequest;
            RequestLabel.Visibility = asking ? Visibility.Visible : Visibility.Collapsed;
            RequestBorder.Visibility = asking ? Visibility.Visible : Visibility.Collapsed;
            if (asking) RequestBox.Focus();
        }

        private async void Create_Click(object sender, RoutedEventArgs e)
        {
            if (_busy) return;
            if (_done)
            {
                DialogResult = true;
                Close();
                return;
            }
            var name = (NameBox.Text ?? "").Trim();
            if (name.Length < 2)
            {
                MessageText.Text = "اكتب اسم المتجر (حرفين على الأقل).";
                NameBox.Focus();
                return;
            }
            string typeValue;
            var choice = ShopTypes.ResolveChoice(
                TypeBox.SelectedItem as ShopType, out typeValue);
            var asking = choice == ShopTypes.Choice.TypeRequest;
            if (choice == ShopTypes.Choice.Missing)
            {
                // No silent 'general': a missing choice is refused here,
                // in words, instead of stored as a type nobody picked.
                // ShopTypes.ResolveChoice is pinned by ShopTypesTests.
                MessageText.Text = "اختار نوع النشاط من القائمة.";
                TypeBox.Focus();
                return;
            }
            var requested = (RequestBox.Text ?? "").Trim();
            if (asking && requested.Length < 2)
            {
                MessageText.Text = "اكتب نوع نشاطك (حرفين على الأقل).";
                RequestBox.Focus();
                return;
            }
            _busy = true;
            CreateButton.IsEnabled = false;
            LaterButton.IsEnabled = false;
            MessageText.Text = "بنجهّز متجرك…";
            string error;
            string didYouMean = null;
            try
            {
                var made = asking
                    ? await _accounts.CreateShopWithTypeRequestAsync(name, requested)
                    : await _accounts.CreateShopAsync(name, typeValue);
                CreatedShopId = made == null ? null : made.ShopId;
                error = made == null ? "UNEXPECTED_ANSWER" : made.Error;
                didYouMean = made == null ? null : made.DidYouMean;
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
                if (asking)
                {
                    // The shop exists and can sell; the written activity is a
                    // request now, not a type. Say so before closing, so the
                    // owner is not left thinking the type was stored as-is.
                    _done = true;
                    MessageText.Text = "متجرك اتعمل وبيقدر يبيع دلوقتي. طلب نوع «" + requested +
                        "» وصل للإدارة، وهيتفعّل على متجرك بعد الموافقة.";
                    CreateButton.Content = "تمام";
                    LaterButton.Visibility = Visibility.Collapsed;
                    CreateButton.Focus();
                    return;
                }
                DialogResult = true;
                Close();
                return;
            }
            MessageText.Text = Explain(error, didYouMean);
        }

        /// <summary>What the shop reads when the server said no. The technical
        /// reason goes to the caller's log, not to the shop owner. On
        /// UNKNOWN_SHOP_TYPE the server's did_you_mean key is named in
        /// words (1387), so a spelling the list does not carry meets a
        /// suggestion the owner can act on, not a dead end.</summary>
        private static string Explain(string reason, string didYouMean)
        {
            if (string.IsNullOrEmpty(reason)) return "تعذر إنشاء المتجر. جرّب تاني.";
            if (reason.IndexOf("NAME_REQUIRED", StringComparison.Ordinal) >= 0)
                return "اكتب اسم المتجر (حرفين على الأقل).";
            if (reason.IndexOf("ACCOUNT_NOT_ACTIVE", StringComparison.Ordinal) >= 0)
                return "الحساب مش مفعّل. كلّم الدعم.";
            if (reason.IndexOf("SHOP_TYPE_INACTIVE", StringComparison.Ordinal) >= 0)
                return "نوع النشاط ده موقوف مؤقتًا. اختار نوع تاني من القائمة أو «حاجة تانية».";
            if (reason.IndexOf("UNKNOWN_SHOP_TYPE", StringComparison.Ordinal) >= 0)
            {
                var suggested = ShopTypes.LabelFor(didYouMean);
                if (!string.IsNullOrEmpty(suggested))
                    return "نوع النشاط ده مش معروف. قصدك «" + suggested +
                        "»؟ اختاره من القائمة أو اختار «حاجة تانية».";
                return "نوع النشاط ده مش معروف. اختار نوع من القائمة أو «حاجة تانية».";
            }
            if (reason.IndexOf("TYPE_NOT_CASHIER", StringComparison.Ordinal) >= 0)
                return "نوع النشاط ده مش متاح للكاشير. اختار نوع تاني من القائمة أو «حاجة تانية».";
            if (reason.IndexOf("PHARMACY_TYPE_LICENCE_ONLY", StringComparison.Ordinal) >= 0)
                return "الصيدلية مش بتتفتح من القائمة. لازم ترخيص معتمد: قدّم إثبات الترخيص من تطبيق " +
                    "التاجر، وبعد الاعتماد المتجر بيبقى صيدلية. لو نشاطك صيدلية اكتب «صيدلية» في " +
                    "«حاجة تانية» والإدارة هتراجعه.";
            if (reason.IndexOf("REQUESTED_TYPE_REQUIRED", StringComparison.Ordinal) >= 0)
                return "اكتب نوع نشاطك (حرفين على الأقل).";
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
