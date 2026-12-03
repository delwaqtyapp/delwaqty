using System.Windows;
using Delwaqty.Pos.Core.Sales;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// The owner's one choice for the receipt header (671): the Delwaqty logo, his own
    /// logo, or the shop name alone. The caller saves it with SyncClient.SetReceiptLogoMode.
    /// </summary>
    public partial class ReceiptLogoModeDialog : Window
    {
        /// <summary>The chosen value (delwaqty / own / none); valid after the dialog returns true.</summary>
        public string Mode { get; private set; }

        public ReceiptLogoModeDialog(string currentMode, bool hasOwnLogo)
        {
            InitializeComponent();
            var m = ReceiptHeader.Preselect(currentMode, hasOwnLogo);
            ModeDelwaqty.IsChecked = m == ReceiptHeader.Delwaqty;
            ModeOwn.IsChecked = m == ReceiptHeader.Own;
            ModeNone.IsChecked = m == ReceiptHeader.None;
            if (!hasOwnLogo) OwnHint.Visibility = Visibility.Visible;
            Mode = m;
        }

        private void Save_Click(object sender, RoutedEventArgs e)
        {
            Mode = ModeNone.IsChecked == true ? ReceiptHeader.None
                 : ModeOwn.IsChecked == true ? ReceiptHeader.Own
                 : ReceiptHeader.Delwaqty;
            DialogResult = true;
            Close();
        }
    }
}
