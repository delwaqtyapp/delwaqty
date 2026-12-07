using System;
using System.Collections.Generic;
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
            ShowFrontDoor();
            NameBox.Focus();
        }

        /// <summary>
        /// "حاجة تانية": a door, not a type. Selecting it swaps the list for the full set
        /// rather than creating a shop called حاجة تانية.
        /// </summary>
        private static readonly ShopTypeChoice MoreChoice =
            new ShopTypeChoice { Value = "", Label = ShopTypes.MoreLabel };

        private bool _expanding;

        /// <summary>
        /// The four words a man opening a shop in a village recognises, plus حاجة تانية -
        /// the labels and the stored values are ShopTypes' table, not this screen's, so the
        /// picker and the test that checks them against the server cannot drift apart.
        /// </summary>
        private void ShowFrontDoor()
        {
            var items = new List<ShopTypeChoice>(ShopTypes.Primary) { MoreChoice };
            TypeBox.ItemsSource = items;
            TypeBox.SelectedIndex = 0;
        }

        private void TypeBox_SelectionChanged(object sender, SelectionChangedEventArgs e)
        {
            if (_expanding) return;
            var chosen = TypeBox.SelectedItem as ShopTypeChoice;
            if (chosen == null || !string.IsNullOrEmpty(chosen.Value)) return;
            // حاجة تانية: the room behind the door. The full list keeps every word the
            // till offered before, so nobody who is not in the four is left without one.
            _expanding = true;
            try
            {
                TypeBox.ItemsSource = new List<ShopTypeChoice>(ShopTypes.All);
                TypeBox.SelectedIndex = 0;
            }
            finally { _expanding = false; }
        }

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
            var type = TypeBox.SelectedItem as ShopTypeChoice;
            if (type != null && string.IsNullOrEmpty(type.Value))
            {
                // "حاجة تانية" is not a type; open the full list instead of creating.
                TypeBox.SelectedIndex = -1;
                TypeBox.ItemsSource = new List<ShopTypeChoice>(ShopTypes.All);
                TypeBox.SelectedIndex = 0;
                MessageText.Text = "اختار نوع النشاط من القايمة.";
                return;
            }
            _busy = true;
            CreateButton.IsEnabled = false;
            LaterButton.IsEnabled = false;
            MessageText.Text = "بنجهّز متجرك…";
            string error;
            try
            {
                var made = await _accounts.CreateShopAsync(name, type == null ? "general" : type.Value);
                // A pharmacy is stored on the server as a legal type and flagged here: 435
                // purged 'pharmacy' from merchants.type on the owner's instruction, and the
                // flag is what a future migration reads to set the type when it comes back.
                // See ShopFlags for the backfill and the commission note.
                if (type != null && type.Pharmacy && made != null && !string.IsNullOrEmpty(made.ShopId))
                    ShopFlags.SavePharmacy(_accounts.DataDir, made.ShopId, true);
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
