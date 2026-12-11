using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Wpf;

namespace Delwaqty.Pos.Wpf.Smoke
{
    /// <summary>
    /// Opens the import door on a fixture file and looks at it. Fails the CI job when a label the
    /// shop must see is missing, and always writes a rendered screenshot so a person can look at
    /// the screen without running the app.
    /// </summary>
    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            var outDir = args.Length > 0 ? args[0] : "ui-smoke";
            Directory.CreateDirectory(outDir);

            var work = Path.Combine(Path.GetTempPath(), "import-smoke-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(work);
            var pictures = Path.Combine(work, "pictures");
            Directory.CreateDirectory(pictures);
            // A real JPEG header and footer: the import only checks the extension, but a file that
            // is not a picture would make the screenshot a lie about what a shop actually gets.
            File.WriteAllBytes(Path.Combine(pictures, "tomato.jpg"),
                new byte[] { 0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0xFF, 0xD9 });
            // The tomato row is refused (its barcode repeats), so its picture is never copied and
            // the picture note must not count it. The potato row is new and will be written, so
            // its picture is the one the note promises - that is the line the smoke looks for.
            File.WriteAllBytes(Path.Combine(pictures, "potato.jpg"),
                new byte[] { 0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0xFF, 0xD9 });
            var csv = Path.Combine(work, "products.csv");
            File.WriteAllText(csv, Fixture(), new UTF8Encoding(true));

            try
            {
                // The window's brushes and its background photo are resources of the CASHIER
                // assembly, not of this harness: without this, ThemeManager looks for
                // assets/sale-bg-day.jpg inside the smoke exe and the render loses its background.
                // WPF sets this once, so it can only be pointed at the cashier before anything
                // else touches it; if it is already set, the window still renders - it just loses
                // the blurred background photo, which belongs to the cashier's resources.
                try { Application.ResourceAssembly = typeof(Delwaqty.Pos.Wpf.App).Assembly; }
                catch (Exception ex) { Console.WriteLine("resource assembly: " + ex.Message); }
                var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
                using (var cache = new RetailCatalogCache(Path.Combine(work, "catalog.db")))
                {
                    var window = new CatalogImportWindow(cache);
                    try { ThemeManager.Apply(window, true); } catch (Exception ex) { Console.WriteLine("theme: " + ex.Message); }
                    window.Width = 1000;
                    window.Height = 780;
                    window.WindowStartupLocation = WindowStartupLocation.Manual;
                    window.Left = 40;
                    window.Top = 40;
                    window.Show();
                    Pump();

                    window.OpenFile(csv);
                    window.OpenPictures(pictures);
                    Pump();
                    window.UpdateLayout();
                    Pump();

                    var texts = new List<string>();
                    Walk(window, texts);
                    Console.WriteLine("visible texts (" + texts.Count + "):");
                    foreach (var t in texts) Console.WriteLine("  | " + t);

                    var problems = new List<string>();
                    // The four things the shop must be able to see on this screen.
                    Expect(texts, "استيراد الأصناف من ملف", "the screen title", problems);
                    Expect(texts, "جديد", "a row that will be created", problems);
                    Expect(texts, "مرفوض", "a row that will be refused", problems);
                    Expect(texts, "استيراد", "the apply button", problems);
                    // And the evidence that it read the file rather than an empty state.
                    Expect(texts, "طماطم", "a product name from the file", problems);
                    Expect(texts, "الصنف ده متكرر مرتين", "the duplicate-name refusal in the shop's words", problems);
                    // The refusal has to point at the other line, not at this row's own number.
                    Expect(texts, "الاسم موجود كمان في السطر", "the other line named as the other line", problems);
                    Expect(texts, "صفوف مرفوضة", "the plural on the refused rows", problems);
                    // The two lines the merchant needs and a single warning total could not give him:
                    // a picture that will be kept with the till, and stock the file did not mention.
                    Expect(texts, "صورة هتتنسخ مع الكاشير", "the picture line", problems);
                    Expect(texts, "من غير ما نتتبع مخزونه", "the untracked-stock line", problems);
                    Expect(texts, "من غير صورة", "the new-without-a-picture line", problems);

                    var rows = window.FindName("RowsList") as ListBox;
                    if (rows == null) problems.Add("the rows list is not on the window");
                    else if (rows.Items.Count != 7)
                        problems.Add("expected 7 rows in the list, found " + rows.Items.Count);

                    if (window.ShownRowCount != 7)
                        problems.Add("expected 7 rows previewed, got " + window.ShownRowCount);

                    var shot = Path.Combine(outDir, "import-window.png");
                    Save(window, shot);
                    Console.WriteLine("screenshot: " + shot + " (" + new FileInfo(shot).Length + " bytes)");

                    // The error state after a preview with rejections: the partial-import
                    // checkbox is showing the previous file's counts and ticked, then an
                    // unreadable file is picked. The error must not sit over that stale
                    // choice - the checkbox goes away, unticked, with the rows.
                    var partial = window.FindName("AcceptPartialCheck") as CheckBox;
                    if (partial == null) problems.Add("the partial-import checkbox is not on the window");
                    else
                    {
                        if (partial.Visibility != Visibility.Visible)
                            problems.Add("the partial-import checkbox is not showing on a preview with rejections");
                        partial.IsChecked = true;
                        Pump();
                        var unreadable = Path.Combine(work, "unreadable.csv");
                        File.WriteAllBytes(unreadable, new byte[] { 0xFF });
                        window.OpenFile(unreadable);
                        Pump();
                        window.UpdateLayout();
                        Pump();
                        if (partial.Visibility != Visibility.Collapsed)
                            problems.Add("the stale partial-import checkbox is still showing over the error state");
                        if (partial.IsChecked == true)
                            problems.Add("the stale partial-import checkbox is still ticked over the error state");
                        if (window.ShownRowCount != 0)
                            problems.Add("expected 0 rows previewed after an unreadable file, got " + window.ShownRowCount);
                        texts.Clear();
                        Walk(window, texts);
                        Expect(texts, "مش متحفظ بترميز UTF-8", "the unreadable-file error in the shop's words", problems);
                        var errorShot = Path.Combine(outDir, "import-window-error.png");
                        Save(window, errorShot);
                        Console.WriteLine("screenshot: " + errorShot + " (" + new FileInfo(errorShot).Length + " bytes)");
                    }

                    if (problems.Count > 0)
                    {
                        Console.WriteLine("SMOKE FAILED:");
                        foreach (var p in problems) Console.WriteLine("  - " + p);
                        return 1;
                    }

                    Console.WriteLine("SMOKE PASSED: the import screen renders with its rows, its refusal and its picture warning, and the error state clears the partial-import choice.");
                    window.Close();
                    return 0;
                }
            }
            catch (Exception ex)
            {
                Console.WriteLine("SMOKE CRASHED: " + ex);
                return 2;
            }
        }

        private static void Expect(List<string> texts, string needle, string what, List<string> problems)
        {
            if (!texts.Any(t => t != null && t.Contains(needle)))
                problems.Add("missing " + what + ": \"" + needle + "\"");
        }

        /// <summary>Three good rows, a duplicate barcode, a row with no name, and a row whose stock cell is blank.</summary>
        private static string Fixture()
        {
            var header = "barcode,name_ar,name_en,category,unit,price,compare_at_price,stock,image,sku,available";
            var lines = new[]
            {
                "6221031234567,طماطم,Tomato,خضروات,kg,12.50,,40,tomato.jpg,,1",
                "6221031234568,بطاطس,Potato,خضروات,kg,9.00,,60,potato.jpg,,1",
                "6221031234569,بصل,Onion,خضروات,kg,7.00,,30,,,1",
                "6221031234567,طماطم تاني,Tomato again,خضروات,kg,13.00,,10,,,1",
                "6221031234570,,No name,خضروات,kg,5.00,,10,,,1",
                ",طماطم,Tomato without a barcode,خضروات,kg,11.00,,10,,,1",
                "6221031234571,شاي,,بقالة,piece,20.00,,,,,1",
            };
            return header + "\r\n" + string.Join("\r\n", lines) + "\r\n";
        }

        private static void Pump()
        {
            for (var i = 0; i < 4; i++)
                Dispatcher.CurrentDispatcher.Invoke(new Action(() => { }), DispatcherPriority.Background);
        }

        /// <summary>Every piece of text the window is showing, from the visual tree itself.</summary>
        private static void Walk(DependencyObject node, List<string> texts)
        {
            var text = node as TextBlock;
            if (text != null && !string.IsNullOrWhiteSpace(text.Text)) texts.Add(text.Text);
            var content = node as ContentControl;
            if (content != null && content.Content is string) texts.Add((string)content.Content);
            var box = node as TextBox;
            if (box != null && !string.IsNullOrWhiteSpace(box.Text)) texts.Add(box.Text);
            var count = VisualTreeHelper.GetChildrenCount(node);
            for (var i = 0; i < count; i++)
                Walk(VisualTreeHelper.GetChild(node, i), texts);
        }

        private static void Save(Window window, string path)
        {
            window.UpdateLayout();
            var width = (int)Math.Ceiling(window.ActualWidth);
            var height = (int)Math.Ceiling(window.ActualHeight);
            if (width <= 0 || height <= 0) throw new InvalidOperationException("window has no size to render");
            var bitmap = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
            bitmap.Render(window);
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(bitmap));
            using (var stream = File.Create(path)) encoder.Save(stream);
        }
    }
}
