using System.Windows;
using System.Windows.Input;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>Small one-field prompt used for amounts, reasons and notes.</summary>
    public partial class InputDialog : Window
    {
        public string Value { get { return ValueBox.Text; } }

        public InputDialog(string title, string prompt, string initial)
        {
            InitializeComponent();
            // Shared brushes, so the prompt matches whatever the till is showing.
            ThemeManager.InitForStartup();
            Title = title;
            PromptText.Text = prompt;
            ValueBox.Text = initial ?? "";
            ValueBox.SelectAll();
            ValueBox.Focus();
        }

        public static string Ask(Window owner, string title, string prompt, string initial)
        {
            var d = new InputDialog(title, prompt, initial) { Owner = owner };
            return d.ShowDialog() == true ? d.Value : null;
        }

        public static decimal? AskAmount(Window owner, string title, string prompt, string initial)
        {
            var text = Ask(owner, title, prompt, initial);
            if (text == null) return null;
            decimal v;
            // The till's own parser: invariant, and it refuses a comma, a currency mark,
            // Arabic-Indic digits or two dots instead of guessing what they mean. A bare
            // decimal.TryParse here read the "12.50" this app prints as 1250 on any Windows
            // whose decimal separator is a comma - a 100x price change on the merchant's
            // catalog, and the same 100x on a quantity, a discount or a drawer count.
            if (!MoneyText.TryParse(text, out v) || v < 0)
            {
                MessageBox.Show(owner, "اكتب الرقم بأرقام إنجليزية وبالنقطة للكسور، مثال 12.50",
                    title, MessageBoxButton.OK, MessageBoxImage.Warning);
                return null;
            }
            return v;
        }

        private void Ok_Click(object sender, RoutedEventArgs e) { DialogResult = true; Close(); }
        private void Cancel_Click(object sender, RoutedEventArgs e) { DialogResult = false; Close(); }
        private void ValueBox_KeyDown(object sender, KeyEventArgs e)
        {
            if (e.Key == Key.Enter) { DialogResult = true; Close(); }
        }
    }
}
