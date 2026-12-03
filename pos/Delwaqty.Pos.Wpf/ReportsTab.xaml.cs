using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>One line of the audit log, as the reports tab draws it.</summary>
    public sealed class AuditRow
    {
        public string Time { get; set; }
        public string Invoice { get; set; }
        public string Action { get; set; }
        public string By { get; set; }
        public string Device { get; set; }
        public string Amount { get; set; }

        /// <summary>A whole-sale void. Partial returns do not exist in the till.</summary>
        public bool IsVoid { get; set; }

        /// <summary>A price edit or sale the cashier was not allowed to make; it is logged even though nothing happened.</summary>
        public bool IsViolation { get; set; }
    }

    /// <summary>
    /// The reports / audit tab body (approved mockup, Dec 3 2026), as its own
    /// control so one owner per file. The window owns the query and the server
    /// log; this control draws it and raises the period the cashier picked.
    ///
    /// Wiring for team 1, in MainWindow.xaml:
    ///     <local:ReportsTab x:Name="ReportsTab" Grid.Row="..." />
    /// and where the log is loaded:
    ///     ReportsTab.PeriodChanged += (s, period) => LoadAudit(period);   // "today" | "week" | "month" | "year"
    ///     ReportsTab.SetLog(rows);        // IEnumerable<AuditRow>
    ///     ReportsTab.SetTotals(sales, invoices, voids, net);              // strings, already formatted
    ///     ReportsTab.SetLastSync("آخر مزامنة 4:15 م");                     // or null when never synced
    /// </summary>
    public partial class ReportsTab : UserControl
    {
        /// <summary>The cashier picked a period: today, week, month or year.</summary>
        public event EventHandler<string> PeriodChanged;

        private readonly List<Button> _periodButtons = new List<Button>();

        public ReportsTab()
        {
            InitializeComponent();
            _periodButtons.Add(TodayButton);
            _periodButtons.Add(WeekButton);
            _periodButtons.Add(MonthButton);
            _periodButtons.Add(YearButton);
            LastSyncText.Text = "لسه ما اتزامنش";
        }

        /// <summary>The rows of the server log, newest first.</summary>
        public void SetLog(IEnumerable<AuditRow> rows)
        {
            LogList.ItemsSource = rows;
        }

        /// <summary>Period totals, already formatted for the shop (e.g. "3602.50 ج.م").</summary>
        public void SetTotals(string sales, int invoices, string voids, string net)
        {
            SalesKpi.Text = "مبيعات " + sales;
            InvoicesKpi.Text = "فواتير " + invoices;
            VoidsKpi.Text = "إلغاء فواتير " + voids;
            NetKpi.Text = "صافي " + net;
        }

        /// <summary>When the log last came down from the server; null shows "not synced yet".</summary>
        public void SetLastSync(string text)
        {
            LastSyncText.Text = string.IsNullOrWhiteSpace(text) ? "لسه ما اتزامنش" : text.Trim();
        }

        private void Period_Click(object sender, RoutedEventArgs e)
        {
            var button = sender as Button;
            if (button == null) return;
            foreach (var b in _periodButtons)
            {
                // the picked period is the only gold one, so the screen answers
                // "which period am I looking at" without reading the numbers
                if (b == button)
                {
                    b.SetResourceReference(BackgroundProperty, "GoldBar");
                    b.Foreground = (System.Windows.Media.Brush)new System.Windows.Media.BrushConverter().ConvertFromString("#2A1560");
                }
                else
                {
                    b.SetResourceReference(BackgroundProperty, "TileBg");
                    b.SetResourceReference(ForegroundProperty, "TabText");
                }
            }

            var handler = PeriodChanged;
            if (handler != null) handler(this, button.Tag as string ?? "today");
        }
    }
}
