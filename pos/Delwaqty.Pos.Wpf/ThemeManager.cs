using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Delwaqty.Pos.Core.Sync;
using Delwaqty.Pos.Core.Theme;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>Day / night theme for the cashier window.
    /// Precedence, first match wins:
    ///  1. env DELWAQTY_THEME=day|night (tour / support, never saved);
    ///  2. this PC's saved choice: theme.txt in the data root (ActivationService.RootDir),
    ///     per machine, not per shop, so a merchant switch keeps the look;
    ///  3. the Windows app theme, through Core's WindowsTheme.Resolve, the same
    ///     rule the lock screen uses.
    /// Fail-closed: an unreadable or unknown value (no registry value, bad
    /// theme.txt) gives the brand look, i.e. night, exactly as
    /// WindowsTheme.Resolve does. The header button switches and saves;
    /// Ctrl+click deletes the saved choice (back to "follow Windows").
    /// Brushes live in Window.Resources as DynamicResource keys, so swapping
    /// them repaints everything with no layout work.</summary>
    public enum ThemeMode { Auto = 0, Day = 1, Night = 2 }

    public static class ThemeManager
    {
        private static Window _main;

        /// <summary>The saved choice: Auto (follow Windows) when nothing is saved.
        /// Settings screens read and set this; they must not store their own copy.</summary>
        public static ThemeMode Mode
        {
            get
            {
                string s = Load();
                return s == "day" ? ThemeMode.Day : s == "night" ? ThemeMode.Night : ThemeMode.Auto;
            }
        }

        /// <summary>True when the day look is showing right now.</summary>
        public static bool IsDay { get { return _day; } }

        /// <summary>Set and save the choice, then repaint. Auto deletes the saved file.</summary>
        public static void SetMode(ThemeMode mode)
        {
            Save(mode == ThemeMode.Day ? "day" : mode == ThemeMode.Night ? "night" : null);
            _day = ResolveDay();
            if (_main != null) Apply(_main, _day);
        }

        private const string FileName = "theme.txt"; // "day" | "night" | missing = auto
        private static bool _day;

        private static string _rootDir;

        private static string SettingPath
        {
            get { return string.IsNullOrEmpty(_rootDir) ? null : Path.Combine(_rootDir, FileName); }
        }

        /// <summary>Call once from the MainWindow constructor, after InitializeComponent.</summary>
        public static void Attach(Window w, string rootDir)
        {
            _rootDir = rootDir;
            _main = w;
            _day = ResolveDay();
            Apply(w, _day);
            var b = w.FindName("ThemeButton") as Button;
            if (b == null) return;
            b.Click += delegate
            {
                bool reset = (System.Windows.Input.Keyboard.Modifiers & System.Windows.Input.ModifierKeys.Control) != 0;
                SetMode(reset ? ThemeMode.Auto : (_day ? ThemeMode.Night : ThemeMode.Day));
            };
        }

        private static bool ResolveDay()
        {
            // Tour / support override: DELWAQTY_THEME=day|night (never saved).
            string forced = Environment.GetEnvironmentVariable("DELWAQTY_THEME");
            if (forced == "day") return true;
            if (forced == "night") return false;
            string saved = Load();
            if (saved == "day") return true;
            if (saved == "night") return false;
            return SystemPrefersLight();
        }

        private static bool SystemPrefersLight()
        {
            return WindowsTheme.Resolve(LockWindow.AppsUseLightTheme()) == AppTheme.Light;
        }

        private static string Load()
        {
            try { var p = SettingPath; return p != null && File.Exists(p) ? File.ReadAllText(p).Trim() : null; }
            catch (Exception) { return null; }
        }

        private static void Save(string value)
        {
            try
            {
                var p = SettingPath;
                if (p == null) return;
                if (value == null) { if (File.Exists(p)) File.Delete(p); }
                else File.WriteAllText(p, value);
            }
            catch (Exception) { /* a failed save only means the choice is not remembered */ }
        }

        private static SolidColorBrush S(string hex)
        {
            return (SolidColorBrush)new BrushConverter().ConvertFromString(hex);
        }

        private static LinearGradientBrush G(string a, string b, double x2, double y2)
        {
            var g = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(x2, y2) };
            g.GradientStops.Add(new GradientStop((Color)ColorConverter.ConvertFromString(a), 0));
            g.GradientStops.Add(new GradientStop((Color)ColorConverter.ConvertFromString(b), 1));
            return g;
        }

        private static LinearGradientBrush G3(string a, string b, string c)
        {
            var g = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(1, 0) };
            g.GradientStops.Add(new GradientStop((Color)ColorConverter.ConvertFromString(a), 0));
            g.GradientStops.Add(new GradientStop((Color)ColorConverter.ConvertFromString(b), 0.55));
            g.GradientStops.Add(new GradientStop((Color)ColorConverter.ConvertFromString(c), 1));
            return g;
        }

        private static ImageBrush Bg(string file)
        {
            var img = new BitmapImage(new Uri("pack://application:,,,/Assets/" + file, UriKind.Absolute));
            return new ImageBrush(img) { Stretch = Stretch.UniformToFill };
        }

        /// <summary>Applies the palette to Application.Resources with no window, for screens
        /// that open before MainWindow (sign-in, buy, lock). Idempotent. Call it from
        /// App.OnStartup before the first window; rootDir is the data root when already known
        /// (null uses AppPaths.DataDir(), the same data root, so the saved theme.txt is always read).</summary>
        public static void InitForStartup(string rootDir = null)
        {
            if (!string.IsNullOrEmpty(rootDir)) _rootDir = rootDir;
            else if (string.IsNullOrEmpty(_rootDir))
            {
                // Same data root App.OnStartup uses; theme.txt is per PC, so no merchant scope is needed.
                try { _rootDir = AppPaths.DataDir(); } catch (Exception) { /* no saved choice then: follow Windows */ }
            }
            _day = ResolveDay();
            Apply(null, _day);
        }

        public static void Apply(Window w, bool day)
        {
            var r = new Dictionary<string, object>();
            if (day)
            {
                r["SaleBg"] = Bg("sale-bg-day.jpg");
                r["GlassBrush"] = G("#CCFFFFFF", "#B8F1EAFF", 0, 1);
                r["GlassBorder"] = S("#88C7B3F0");
                r["CardBrush"] = G("#F2FFFFFF", "#E6EFE6FF", 0, 1);
                r["TextMain"] = S("#2A1560");
                r["TextSub"] = S("#6A5A9A");
                r["GoldText"] = S("#B7791F");
                r["ChipText"] = S("#0B7A66");
                r["HeaderBrush"] = G3("#B3F3ECFF", "#B3E1D2FB", "#B3F6F0FF");
                r["HeaderText"] = S("#2A1560");
                r["HeaderSub"] = S("#5B4A8F");
                r["TabStripBrush"] = S("#CCF3ECFF");
                r["TabText"] = S("#4A3A8A");
                // The selected tab was the last colour in the strip written inline in the
                // XAML. Same values in both themes today; the point is that it now has one
                // place to be changed from.
                r["TabPillBg"] = S("#5B3FC4");
                r["TabPillBorder"] = S("#F5C24A");
                r["TabPillFg"] = S("#FFFFFF");
                r["StatusBg"] = S("#E6E6DDFA");
                r["StatusFg"] = S("#4A3A8A");
                r["SearchPillBg"] = S("#D9FFFFFF");
                // A field is a pane of glass, not a white hole: the search pill and the discount
                // box sit on the same violet-white as the panes they live in, with the gold rim.
                r["FieldBg"] = G("#F2F6F1FF", "#EDE4DDFA", 0, 1);
                r["FieldBorder"] = S("#CCB7791F");
                r["HeaderPillBg"] = S("#D9FFFFFF");
                r["HeaderPillAltBg"] = S("#E6F3EDFF");
                r["HeaderPillFg"] = S("#2A1560");
                r["HeaderPillBorder"] = S("#99B7791F");
                r["TotalBg"] = S("#66FFF3C4");
                r["CartRow"] = S("#B3FFFFFF");
                r["CartRowAlt"] = S("#80F3EDFF");
                r["CartHeadBg"] = S("#D9CCF5");
                r["CartHeadFg"] = S("#4A2FA8");
                r["CancelFg"] = S("#C0304A");
                r["TileBg"] = S("#CCFFFFFF");
                r["TileBorder"] = S("#66B9A5E8");
                r["NoteText"] = S("#B45309");
                r["BodyBg"] = S("#E6F3EEFB"); // .9 alpha: the Cairo scene shows faintly, like the sale tab
            }
            else
            {
                r["SaleBg"] = Bg("sale-bg.jpg");
                r["GlassBrush"] = G("#A06A44D0", "#B0341C80", 0, 1);
                r["GlassBorder"] = S("#55B79CFF");
                r["CardBrush"] = G("#E07A55E0", "#E0402290", 0, 1);
                r["TextMain"] = S("#FFFFFF");
                r["TextSub"] = S("#C9BDEB");
                r["GoldText"] = S("#F5C24A");
                r["ChipText"] = S("#7CF2DC");
                r["HeaderBrush"] = G3("#D134147A", "#D14A2A9A", "#D11B0B3A"); // ~.82 alpha: white header text stays legible over the bright sky band
                r["HeaderText"] = S("#FFFFFF");
                r["HeaderSub"] = S("#D7C8FF");
                r["TabStripBrush"] = S("#AA1B0B3A");
                r["TabText"] = S("#C9BDEB");
                r["TabPillBg"] = S("#5B3FC4");
                r["TabPillBorder"] = S("#F5C24A");
                r["TabPillFg"] = S("#FFFFFF");
                r["StatusBg"] = S("#CC1B0B3A");
                r["StatusFg"] = S("#C9BDEB");
                r["SearchPillBg"] = S("#55FFFFFF");
                r["FieldBg"] = G("#8A6A44D0", "#9A341C80", 0, 1);
                r["FieldBorder"] = S("#B3F5C24A");
                r["HeaderPillBg"] = S("#5900C9A7");
                r["HeaderPillAltBg"] = S("#40FFFFFF");
                r["HeaderPillFg"] = S("#FFFFFF");
                r["HeaderPillBorder"] = S("#66F5C24A");
                r["TotalBg"] = S("#3A1B0B3A");
                r["CartRow"] = S("#2AFFFFFF");
                r["CartRowAlt"] = S("#18FFFFFF");
                r["CartHeadBg"] = S("#3A2A6E");
                r["CartHeadFg"] = S("#F5C24A");
                r["CancelFg"] = S("#FF8FA0");
                r["TileBg"] = S("#552A1580");
                r["TileBorder"] = S("#667A5CE0");
                r["NoteText"] = S("#FFB74D");
                r["BodyBg"] = S("#E61B0B3A");
            }
            // Same in both themes: the gold days/status bar.
            r["GoldBar"] = G3("#E8B23A", "#F5C24A", "#F5D071");
            // Window resources for the main window; application resources so dialogs
            // opened later (payment, receipt, ...) pick the same brushes.
            foreach (var kv in r)
            {
                if (w != null) w.Resources[kv.Key] = kv.Value;
                if (Application.Current != null) Application.Current.Resources[kv.Key] = kv.Value;
            }
            if (w == null) return;
            var b = w.FindName("ThemeButton") as Button;
            if (b != null) b.Content = day ? "🌙" : "☀";
            ApplyCaption(w, day);
        }

        // ---- The window frame ----
        // The cashier fills the screen, so the title bar is the only piece of chrome the
        // merchant sees, and it was plain Windows white in both themes: a white strip above
        // a violet sunset. Windows 11 (22000+) and Windows 10 2004+ let the app colour it.
        // Every call is best effort: an older Windows, a stripped-down shell or a denied
        // DWM call leaves the stock title bar, which is what shipped before this, so a
        // failure here cannot break the window.
        private const int DwmUseImmersiveDarkMode = 20;
        private const int DwmCaptionColor = 35;
        private const int DwmTextColor = 36;

        [DllImport("dwmapi.dll", PreserveSig = true)]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

        private static void ApplyCaption(Window w, bool day)
        {
            try
            {
                var hwnd = new System.Windows.Interop.WindowInteropHelper(w).Handle;
                if (hwnd == IntPtr.Zero) return;

                // 1 = dark frame, 0 = light frame. The night theme is dark, so its frame is.
                int dark = day ? 0 : 1;
                DwmSetWindowAttribute(hwnd, DwmUseImmersiveDarkMode, ref dark, sizeof(int));

                // The header the frame sits above, as a COLORREF (0x00BBGGRR).
                int caption = day ? 0x00FFECF3 : 0x007A1434;
                DwmSetWindowAttribute(hwnd, DwmCaptionColor, ref caption, sizeof(int));
                int text = day ? 0x0060152A : 0x00FFFFFF;
                DwmSetWindowAttribute(hwnd, DwmTextColor, ref text, sizeof(int));
            }
            catch (Exception) { /* the stock title bar is an acceptable answer */ }
        }
    }
}
