using System;
using Delwaqty.Pos.Core.Drawer;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>The cash drawer at the till: one pulse down the receipt printer's cable.</summary>
    internal static class Drawer
    {
        /// <summary>
        /// Opens the drawer. Returns null when the drawer is off or the pulse was
        /// sent, otherwise a plain-Arabic warning for the cashier.
        ///
        /// UNPROVEN UNTIL A REAL SHOP RUNS IT. The bytes and the RAW path are the
        /// standard ESC/POS pulse, but no drawer has been opened by this build yet:
        /// the first shop that switches it on is the test. Nothing depends on it —
        /// a failure only shows the yellow warning, and the sale is already
        /// recorded, so the till never stops for the drawer.
        /// </summary>
        public static string TryPulse(DrawerSettings settings)
        {
            if (settings == null || !DrawerPulse.ShouldPulse(settings.Enabled, true)) return null;
            if (string.IsNullOrWhiteSpace(settings.PrinterName))
                return "الدرج مفعّل لكن اسم الطابعة فارغ. اكتب اسم الطابعة في إعدادات الدرج، والبيع ماشي عادي.";
            string error;
            if (RawPrinter.TrySend(settings.PrinterName, DrawerPulse.Build(settings.Pin), out error)) return null;
            return "الدرج لم يفتح (" + error + "). البيع مسجّل عادي — افتح الدرج يدوياً أو راجع اسم الطابعة.";
        }
    }
}
