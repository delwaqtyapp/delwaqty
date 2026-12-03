using System.Windows;
using System.Windows.Media;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>Motion settings for the selling screen. On weak graphics
    /// (render tier below 2) the micro-motion collapses to zero duration, so
    /// no frames are spent on animation. Read once at start.</summary>
    public static class SaleFx
    {
        private static readonly bool Low = (RenderCapability.Tier >> 16) < 2;

        /// <summary>Press/hover motion: 150 ms, or none on weak machines.</summary>
        public static readonly Duration Press =
            Low ? new Duration(System.TimeSpan.Zero) : new Duration(System.TimeSpan.FromMilliseconds(150));
    }
}
