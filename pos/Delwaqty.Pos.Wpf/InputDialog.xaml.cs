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
            if (!MoneyText.TryParse(text, out v) || v < 0)
            {
                MessageBox.Show(owner, "أدخل رقماً صحيحاً", title, MessageBoxButton.OK, MessageBoxImage.Warning);
                return null;
            }
            return v;
        }

        /// <summary>
        /// The same box for a QUANTITY. A shop that sells by weight sells 0.125 kg, and the money
        /// parser's two decimals refuse it - so the quantity box asks a quantity question.
        /// </summary>
        public static decimal? AskQuantity(Window owner, string title, string prompt, string initial)
        {
            var text = Ask(owner, title, prompt, initial);
            if (text == null) return null;
            decimal v;
            string problem;
            if (!MoneyText.TryParseQuantity(text, out v, out problem) || v < 0)
            {
                // The parser's own line when it has one: an ambiguous 1,234 is a refusal the
                // cashier can fix, and "enter a valid quantity" over a valid number is what made
                // the old message useless. Every other refusal has no line of its own.
                MessageBox.Show(owner, problem ?? "أدخل كمية صحيحة", title,
                    MessageBoxButton.OK, MessageBoxImage.Warning);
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
