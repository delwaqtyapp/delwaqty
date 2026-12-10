using System;
using System.IO;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>Cart grid cell edit must refresh the displayed total.
    /// The cashier edits Qty/UnitPrice in the grid itself (#1628 made the
    /// columns bindable): the line's Total and the sale's Total are
    /// live-computed, but TotalText is a snapshot that only RefreshTotal()
    /// updates — and nothing called it on a cell edit, so the screen kept
    /// showing the pre-edit total until the next cart action.
    ///
    /// WPF cannot run on Linux, so this is a wiring probe, not a live
    /// render (same class of evidence as SaleLine_CartColumns_Are_Bindable_Properties):
    /// it pins that the CartGrid wires CellEditEnding to a handler that
    /// refreshes the row totals and the grand total. The WPF build in CI
    /// proves the handler compiles; the behaviour itself is covered by the
    /// Windows proof checklist on a real PC.</summary>
    public class CartTotalRefreshTests
    {
        [Fact]
        public void CellEditEnding_Refreshes_Total_After_Cell_Edit()
        {
            var wpfDir = FindWpfDir();
            var xaml = File.ReadAllText(Path.Combine(wpfDir, "MainWindow.xaml"));
            var code = File.ReadAllText(Path.Combine(wpfDir, "MainWindow.xaml.cs"));

            // (1) The CartGrid wires CellEditEnding — not just any grid, and
            // not just the string somewhere in the file.
            var gridAt = xaml.IndexOf("<DataGrid x:Name=\"CartGrid\"", StringComparison.Ordinal);
            Assert.True(gridAt >= 0, "CartGrid not found in MainWindow.xaml");
            var tagEnd = xaml.IndexOf(">", gridAt, StringComparison.Ordinal);
            Assert.True(tagEnd > gridAt, "CartGrid opening tag not closed");
            var tag = xaml.Substring(gridAt, tagEnd - gridAt);
            Assert.Contains("CellEditEnding=\"CartGrid_CellEditEnding\"", tag);

            // (2) The handler exists and refreshes both the row totals and
            // the grand total after the edit commits.
            var handlerAt = code.IndexOf("void CartGrid_CellEditEnding(object sender, DataGridCellEditEndingEventArgs e)", StringComparison.Ordinal);
            Assert.True(handlerAt >= 0, "CartGrid_CellEditEnding handler not found in MainWindow.xaml.cs");
            var body = code.Substring(handlerAt, Math.Min(1500, code.Length - handlerAt));
            Assert.Contains("RefreshTotal()", body);
            Assert.Contains("CartGrid.Items.Refresh()", body);
        }

        private static string FindWpfDir()
        {
            // The test assembly runs from bin/<config>/net8.0 under the repo
            // checkout: walk up until the WPF sources are found.
            var dir = new DirectoryInfo(AppContext.BaseDirectory);
            while (dir != null)
            {
                var candidate = Path.Combine(dir.FullName, "pos", "Delwaqty.Pos.Wpf");
                if (File.Exists(Path.Combine(candidate, "MainWindow.xaml"))
                    && File.Exists(Path.Combine(candidate, "MainWindow.xaml.cs")))
                    return candidate;
                dir = dir.Parent;
            }
            throw new FileNotFoundException(
                "probe needs a repo checkout: pos/Delwaqty.Pos.Wpf/MainWindow.xaml not found above " + AppContext.BaseDirectory);
        }
    }
}
