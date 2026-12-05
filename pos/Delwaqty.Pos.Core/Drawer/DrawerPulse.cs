using System;

namespace Delwaqty.Pos.Core.Drawer
{
    /// <summary>
    /// The bytes that open a cash drawer through an ESC/POS receipt printer.
    ///
    /// ESC p m t1 t2 — "generate pulse": m selects the drawer connector (0 = pin 2,
    /// 1 = pin 5), t1/t2 are the on and off times in 2 ms units. 0x3C 0x78 (60/120)
    /// is the usual pair. The bytes go to the printer raw, not as a document.
    ///
    /// No USB path: a drawer connected straight to the PC would need a different
    /// protocol and a driver per model, and a shop that has one has a printer
    /// anyway. The pulse rides the printer cable it is already plugged into.
    /// </summary>
    public static class DrawerPulse
    {
        public const int Pin2 = 2;
        public const int Pin5 = 5;

        public static bool ValidPin(int pin) { return pin == Pin2 || pin == Pin5; }

        /// <summary>The raw bytes for one pulse on the given connector.</summary>
        public static byte[] Build(int pin)
        {
            var m = pin == Pin5 ? (byte)0x01 : (byte)0x00;
            return new byte[] { 0x1B, 0x70, m, 0x3C, 0x78 };
        }

        /// <summary>
        /// The one decision: does this sale open the drawer? A sale that was not
        /// recorded must never open it, and a drawer that is switched off is never
        /// opened by the till.
        /// </summary>
        public static bool ShouldPulse(bool drawerEnabled, bool saleRecorded)
        {
            return drawerEnabled && saleRecorded;
        }

        /// <summary>Plain Arabic for the settings screen.</summary>
        public static string Describe(int pin)
        {
            return pin == Pin5 ? "بن 5" : "بن 2";
        }
    }
}
