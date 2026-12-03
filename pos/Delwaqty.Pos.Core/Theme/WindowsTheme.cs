using System;

namespace Delwaqty.Pos.Core.Theme
{
    /// <summary>The two looks the cashier ships in (owner-approved mockups, Dec 3 2026).</summary>
    public enum AppTheme
    {
        Dark = 0,
        Light = 1,
    }

    /// <summary>
    /// Which look to use. The cashier follows the Windows app theme, the same
    /// way the customer app follows the phone's, so a shop never has to set it
    /// twice. Reading the registry happens in the WPF layer; this is only the
    /// rule, so it can be tested off Windows.
    /// </summary>
    public static class WindowsTheme
    {
        /// <param name="appsUseLightTheme">
        /// HKCU\...\Themes\Personalize\AppsUseLightTheme: 1 = light, 0 = dark,
        /// null = not readable (Windows 7, a fresh profile, a locked-down PC).
        /// </param>
        public static AppTheme Resolve(int? appsUseLightTheme)
        {
            return appsUseLightTheme == 1 ? AppTheme.Light : AppTheme.Dark;
        }
    }
}
