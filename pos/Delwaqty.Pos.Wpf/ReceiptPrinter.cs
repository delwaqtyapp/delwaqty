using System;
using System.Collections.Generic;
using System.Linq;
using System.Printing;
using System.Windows;
using System.Windows.Controls;
using Delwaqty.Pos.Core.Printing;
using Microsoft.Win32;

namespace Delwaqty.Pos.Wpf
{
    internal enum PrintOutcome
    {
        Printed,
        Cancelled,
        Failed,
    }

    /// <summary>
    /// Printing a receipt without asking the cashier anything. The printer is chosen
    /// once per device and remembered; the paper is set to the 80mm roll the receipt
    /// is laid out for. Before this, every single sale opened the Windows print dialog
    /// on a screen that had to be closed with a finger on a touch till.
    ///
    /// Nothing here can fail a sale: the sale is committed before the receipt opens,
    /// and a print failure only says so.
    /// </summary>
    internal static class ReceiptPrinter
    {
        private const string KeyPath = @"Software\Delwaqty\Cashier";
        private const string ValueName = "ReceiptPrinter";

        /// <summary>The printer this device prints to, or null when none was chosen yet.</summary>
        public static string SavedName()
        {
            try
            {
                using (var key = Registry.CurrentUser.OpenSubKey(KeyPath))
                {
                    var name = key == null ? null : key.GetValue(ValueName) as string;
                    return string.IsNullOrWhiteSpace(name) ? null : name;
                }
            }
            catch { return null; }
        }

        public static void SaveName(string fullName)
        {
            if (string.IsNullOrWhiteSpace(fullName)) return;
            try
            {
                using (var key = Registry.CurrentUser.CreateSubKey(KeyPath))
                {
                    if (key != null) key.SetValue(ValueName, fullName, RegistryValueKind.String);
                }
            }
            catch { /* a locked registry must not stop a sale; the dialog returns */ }
        }

        public static void ForgetName()
        {
            try
            {
                using (var key = Registry.CurrentUser.OpenSubKey(KeyPath, true))
                {
                    if (key != null) key.DeleteValue(ValueName, false);
                }
            }
            catch { }
        }

        /// <summary>The saved queue, or null when the name is gone (printer removed, renamed, another PC).</summary>
        public static PrintQueue Find(string fullName)
        {
            if (string.IsNullOrWhiteSpace(fullName)) return null;
            try
            {
                var server = new LocalPrintServer();
                foreach (var queue in server.GetPrintQueues(new[]
                         {
                             EnumeratedPrintQueueTypes.Local,
                             EnumeratedPrintQueueTypes.Connections,
                         }))
                {
                    // FullName only. The saved value is always a FullName, so the Name
                    // comparison added no valid match - and it could pick the wrong
                    // queue: a connected queue named "Receipt" could win over the local
                    // one the shop actually chose, and receipts then printed silently on
                    // another printer.
                    if (string.Equals(queue.FullName, fullName, StringComparison.OrdinalIgnoreCase)) return queue;
                }
            }
            catch { }
            return null;
        }

        /// <summary>
        /// What is wrong with this queue, or null. The flags live on PrintQueue and
        /// need a spooler, so they are read here and decided in Core; every read is
        /// guarded because a stopped spooler throws rather than answering.
        /// </summary>
        public static string Unhealthy(PrintQueue queue)
        {
            if (queue == null) return null;
            bool offline = false, paused = false, inError = false, outOfPaper = false;
            try { offline = queue.IsOffline; } catch { }
            try { paused = queue.IsPaused; } catch { }
            try { inError = queue.IsInError; } catch { }
            try { outOfPaper = queue.IsOutOfPaper; } catch { }
            return PrinterHealth.Problem(offline, paused, inError, outOfPaper);
        }

        /// <summary>Lets the shop change printer without a sale in front of them. True when one was chosen.</summary>
        public static bool Choose(Window owner)
        {
            string chosen;
            try
            {
                var dlg = new PrintDialog();
                var current = Find(SavedName());
                if (current != null)
                {
                    try { dlg.PrintQueue = current; } catch { }
                }
                if (dlg.ShowDialog() != true || dlg.PrintQueue == null) return false;
                chosen = dlg.PrintQueue.FullName;
            }
            catch (Exception)
            {
                // A stopped spooler or a driver that refuses the dialog throws here, on
                // the UI thread, with no handler above it: the till would exit with the
                // sale already committed. A printer that cannot be chosen is not fatal.
                return false;
            }
            SaveName(chosen);
            // Say it only if it stuck: a locked registry would otherwise report a
            // printer that the next receipt will not print to.
            return string.Equals(SavedName(), chosen, StringComparison.OrdinalIgnoreCase);
        }

        /// <summary>
        /// Prints one receipt. Asks for a printer only when this device has none saved
        /// or the saved one is gone; otherwise it prints straight out.
        /// </summary>
        public static PrintOutcome Print(Window owner, Func<double, FrameworkElement> buildPaper,
                                         string jobName, out string error)
        {
            error = null;

            PrintTicket pickedTicket = null;
            var queue = Find(SavedName());
            if (queue != null)
            {
                // A queue that is offline, paused, in error or out of paper swallows
                // the job and reports success: the spooler takes it, PrintVisual
                // returns, and no paper comes out. Say so and offer another printer -
                // never block the sale, the receipt can be reprinted.
                var problem = Unhealthy(queue);
                if (problem != null)
                {
                    var again = MessageBox.Show(owner,
                        "الطابعة المحفوظة: " + problem + ".\nتحب تختار طابعة تانية؟",
                        "الطابعة", MessageBoxButton.YesNo, MessageBoxImage.Warning);
                    if (again != MessageBoxResult.Yes)
                    {
                        error = problem;
                        return PrintOutcome.Failed;
                    }
                    if (!Choose(owner))
                    {
                        error = problem;
                        return PrintOutcome.Failed;
                    }
                    queue = Find(SavedName());
                    if (queue == null) { error = "لم يتم اختيار طابعة"; return PrintOutcome.Failed; }
                }
            }
            if (queue == null)
            {
                try
                {
                    var pick = new PrintDialog();
                    if (pick.ShowDialog() != true) return PrintOutcome.Cancelled;
                    queue = pick.PrintQueue;
                    // Keep the settings the cashier accepted in that dialog (copies,
                    // paper, orientation). Holding only the queue dropped them: the
                    // receipt went out through a fresh dialog's defaults, so two copies
                    // asked for printed one, on this receipt only.
                    pickedTicket = pick.PrintTicket;
                }
                catch (Exception ex)
                {
                    // No spooler, no driver, no dialog: report it, never throw into the
                    // dispatcher. The sale is already committed by the time we are here.
                    error = ex.Message;
                    return PrintOutcome.Failed;
                }
                if (queue == null) { error = "لم يتم اختيار طابعة"; return PrintOutcome.Failed; }
                SaveName(queue.FullName);
            }

            try
            {
                var dlg = new PrintDialog { PrintQueue = queue };
                if (pickedTicket != null)
                {
                    try { dlg.PrintTicket = pickedTicket; }
                    catch { /* a driver that refuses the ticket keeps its own defaults */ }
                }
                // After the ticket: the roll size is this till's decision, not the
                // dialog's, so it is applied last and wins.
                ApplyRollPaper(dlg, queue);

                var pageWidth = dlg.PrintableAreaWidth;
                if (double.IsNaN(pageWidth) || pageWidth <= 0)
                    pageWidth = RollPaper.MillimetresToDip(RollPaper.StandardRollMm);

                // Even on a driver that calls its paper A4, the receipt is laid out at
                // 80mm and centred, so the columns stay where the shop expects them.
                var roll = RollPaper.MillimetresToDip(RollPaper.StandardRollMm);
                var paperWidth = Math.Min(pageWidth, roll);

                var paper = buildPaper(paperWidth);
                var host = new Grid { Width = pageWidth };
                host.Children.Add(paper);
                host.Measure(new Size(pageWidth, double.PositiveInfinity));
                host.Arrange(new Rect(host.DesiredSize));
                dlg.PrintVisual(host, jobName);
                return PrintOutcome.Printed;
            }
            catch (Exception ex)
            {
                error = ex.Message;
                return PrintOutcome.Failed;
            }
        }

        /// <summary>
        /// Puts the ticket on the 80mm roll the driver offers. When the driver offers
        /// nothing near 80mm the ticket is left as it is: a media size the driver does
        /// not know is refused at submit, and a refusal is worse than its default paper.
        /// </summary>
        private static void ApplyRollPaper(PrintDialog dlg, PrintQueue queue)
        {
            try
            {
                // Clone: a frozen ticket refuses the writes below, and the dialog hands
                // out whatever the driver gave it.
                var ticket = dlg.PrintTicket == null ? null : dlg.PrintTicket.Clone();
                if (ticket == null) return;
                var caps = queue.GetPrintCapabilities(ticket);
                var sizes = caps == null ? null : caps.PageMediaSizeCapability;
                if (sizes == null || sizes.Count == 0) return;

                var widths = new List<double>();
                foreach (var size in sizes)
                {
                    if (size.Width.HasValue) widths.Add(size.Width.Value);
                }
                var target = RollPaper.MillimetresToDip(RollPaper.StandardRollMm);
                var picked = RollPaper.PickWidth(widths, target,
                                                 RollPaper.MillimetresToDip(RollPaper.ToleranceMm));
                if (!picked.HasValue) return;

                var chosen = sizes
                    .Where(s => s.Width.HasValue && Math.Abs(s.Width.Value - picked.Value) <= 0.5)
                    .OrderBy(s => s.PageMediaSizeName == PageMediaSizeName.Unknown ? 1 : 0)
                    .ThenBy(s => s.Height ?? double.MaxValue)
                    .FirstOrDefault();
                if (chosen != null) ticket.PageMediaSize = chosen;
                ticket.PageOrientation = PageOrientation.Portrait;
                dlg.PrintTicket = ticket;
            }
            catch { /* a driver that refuses to answer still prints on its defaults */ }
        }
    }
}
