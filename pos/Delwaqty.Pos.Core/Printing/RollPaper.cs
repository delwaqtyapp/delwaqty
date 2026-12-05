using System;
using System.Collections.Generic;

namespace Delwaqty.Pos.Core.Printing
{
    /// <summary>
    /// The arithmetic behind an 80mm receipt roll, kept out of the WPF layer so it
    /// can be tested without a printer. A driver reports its paper in device
    /// independent pixels (1/96 inch), never in millimetres, and the shop's printer
    /// is not always the one the driver thinks it is, so both facts are handled here.
    /// </summary>
    public static class RollPaper
    {
        /// <summary>Device independent pixels per millimetre (96 dpi / 25.4).</summary>
        public const double DipPerMm = 96.0 / 25.4;

        /// <summary>The roll the cashier prints on.</summary>
        public const double StandardRollMm = 80.0;

        /// <summary>
        /// How far a reported paper width may sit from 80mm and still be treated as
        /// the roll: wide enough for the 76mm and 72mm printable areas drivers report,
        /// far too narrow to accept A4 (210mm) or Letter.
        /// </summary>
        public const double ToleranceMm = 12.0;

        public static double MillimetresToDip(double mm)
        {
            return mm * DipPerMm;
        }

        /// <summary>
        /// The width to print the receipt at, out of the widths the driver says it
        /// supports, or null when the driver knows nothing near 80mm. Null means
        /// "leave the driver's own paper alone" rather than guessing a size it will
        /// reject at submit.
        /// </summary>
        public static double? PickWidth(IEnumerable<double> supportedWidthsDip, double targetDip, double toleranceDip)
        {
            if (supportedWidthsDip == null) return null;
            double? best = null;
            double bestGap = double.MaxValue;
            foreach (var width in supportedWidthsDip)
            {
                if (double.IsNaN(width) || double.IsInfinity(width) || width <= 0) continue;
                var gap = Math.Abs(width - targetDip);
                if (gap < bestGap) { bestGap = gap; best = width; }
            }
            if (!best.HasValue || bestGap > toleranceDip) return null;
            return best;
        }

        /// <summary>
        /// The largest font size at which a line of <paramref name="columns"/> monospaced
        /// characters fits the printable width. Widths scale linearly with the size, so
        /// one measurement at any size is enough. Never above <paramref name="maxSize"/>
        /// (a receipt is not a poster) and never below 4 (unreadable is worse than wrapped).
        /// </summary>
        public static double FitFontSize(double availableDip, double measuredWidthDip, double measuredAtSize, double maxSize)
        {
            if (availableDip <= 0 || measuredWidthDip <= 0 || measuredAtSize <= 0) return maxSize;
            var size = measuredAtSize * (availableDip / measuredWidthDip);
            if (size > maxSize) return maxSize;
            if (size < 4.0) return 4.0;
            return size;
        }
    }
}
