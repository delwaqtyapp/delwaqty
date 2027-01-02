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
using Delwaqty.Pos.Core.Accounts;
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

                    window.Close();

                    CreateShopSmoke(outDir, work, problems);

                    if (problems.Count > 0)
                    {
                        Console.WriteLine("SMOKE FAILED:");
                        foreach (var p in problems) Console.WriteLine("  - " + p);
                        return 1;
                    }

                    Console.WriteLine("SMOKE PASSED: the import screen renders with its rows, its refusal and its picture warning, the error state clears the partial-import choice, and the create-shop window grows to fit the type-request field and its success message without clipping its buttons.");
                    return 0;
                }
            }
            catch (Exception ex)
            {
                Console.WriteLine("SMOKE CRASHED: " + ex);
                return 2;
            }
        }


        /// <summary>
        /// The create-shop window in its two states (UI review on #1935): the
        /// type-request field hidden, then shown with the success message after
        /// a "حاجة تانية" creation. The window used to be a fixed 470px with
        /// NoResize, so the field plus a wrapped message pushed the buttons
        /// past the bottom edge; it now sizes to content, and this proves the
        /// grown window still holds its buttons inside its own bounds. Both
        /// states are rendered to PNGs the run uploads as artifacts.
        ///
        /// The success state is staged with the same property sets Create_Click
        /// makes on its success branch (message text, button label, Later
        /// collapsed): CI has no server to create a shop against, and the
        /// layout under test is exactly those controls at those values.
        /// </summary>
        private static void CreateShopSmoke(string outDir, string work, List<string> problems)
        {
            var dataDir = Path.Combine(work, "account-data");
            Directory.CreateDirectory(dataDir);
            var accounts = new AccountContext(dataDir);
            var win = new CreateShopWindow(accounts);
            try { ThemeManager.Apply(win, true); } catch (Exception ex) { Console.WriteLine("theme: " + ex.Message); }
            win.WindowStartupLocation = WindowStartupLocation.Manual;
            win.Left = 40;
            win.Top = 40;
            win.Show();
            Pump();
            win.UpdateLayout();
            Pump();
            LogLayout(win);

            var nameBox = win.FindName("NameBox") as TextBox;
            var typeBox = win.FindName("TypeBox") as ComboBox;
            var requestLabel = win.FindName("RequestLabel") as TextBlock;
            var requestBorder = win.FindName("RequestBorder") as Border;
            var requestBox = win.FindName("RequestBox") as TextBox;
            // 1448: the merchant's phone. The window refuses to create anything without it, so a
            // harness that does not know the control exists goes green with it clipped, mis-sized or
            // absent - and a guard that cannot see a control reads as coverage of it.
            var ownerPhone = win.FindName("OwnerPhoneBox") as TextBox;
            var message = win.FindName("MessageText") as TextBlock;
            var create = win.FindName("CreateButton") as Button;
            var later = win.FindName("LaterButton") as Button;
            if (nameBox == null || typeBox == null || requestLabel == null || requestBorder == null ||
                requestBox == null || ownerPhone == null || message == null || create == null || later == null)
            {
                problems.Add("the create-shop window is missing one of its named controls");
                win.Close();
                return;
            }

            // State 1: a listed type chosen, the request field hidden.
            if (requestBorder.Visibility != Visibility.Collapsed)
                problems.Add("the type-request field is showing before \"حاجة تانية\" is chosen");
            if (requestLabel.Visibility != Visibility.Collapsed)
                problems.Add("the type-request label is showing before \"حاجة تانية\" is chosen");
            var texts = new List<string>();
            Walk(win, texts);
            Expect(texts, "اسم متجرك إيه؟", "the create-shop title", problems);
            Expect(texts, "إنشاء المتجر", "the create button", problems);
            Expect(texts, "رقم موبايل التاجر", "the merchant-phone label", problems);
            var hiddenHeight = win.ActualHeight;
            if (!Inside(win, create)) problems.Add("the create button is clipped with the request field hidden");
            if (!Inside(win, later)) problems.Add("the later button is clipped with the request field hidden");
            if (!Inside(win, ownerPhone)) problems.Add("the merchant-phone box is clipped with the request field hidden");
            var hiddenShot = Path.Combine(outDir, "create-shop-window-field-hidden.png");
            Save(win, hiddenShot);
            Console.WriteLine("screenshot: " + hiddenShot + " (" + new FileInfo(hiddenShot).Length + " bytes)");

            // The required-phone branch, driven through the real click handler rather than faked: an
            // empty number must be refused in the message line and must not reach the network. The
            // handler returns before its first await when the box is empty, so this is safe offline.
            nameBox.Text = "محل تجريبي";
            ownerPhone.Text = "";
            create.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Pump();
            win.UpdateLayout();
            Pump();
            if (!(message.Text ?? "").Contains("اكتب رقم موبايل التاجر"))
                problems.Add("an empty merchant phone was not refused in the message line: [" +
                    (message.Text ?? "") + "]");

            // State 2: "حاجة تانية" chosen through the real selection handler,
            // then the success state Create_Click leaves behind.
            ShopType asking = null;
            foreach (var item in typeBox.Items)
            {
                var t = item as ShopType;
                if (t != null && t.IsTypeRequest) asking = t;
            }
            if (asking == null)
            {
                problems.Add("the type list has no type-request entry");
                win.Close();
                return;
            }
            typeBox.SelectedItem = asking;
            Pump();
            win.UpdateLayout();
            Pump();
            if (requestBorder.Visibility != Visibility.Visible)
                problems.Add("choosing \"حاجة تانية\" did not reveal the type-request field");

            nameBox.Text = "محل تجريبي";
            requestBox.Text = "حلويات شرقية";
            message.Text = "متجرك اتعمل وبيقدر يبيع دلوقتي. طلب نوع «حلويات شرقية» وصل للإدارة، وهيتفعّل على متجرك بعد الموافقة.";
            create.Content = "تمام";
            later.Visibility = Visibility.Collapsed;
            Pump();
            win.UpdateLayout();
            Pump();

            texts.Clear();
            Walk(win, texts);
            Expect(texts, "وصل للإدارة", "the type-request success message", problems);
            Expect(texts, "تمام", "the success-state button label", problems);
            if (win.ActualHeight <= hiddenHeight)
                problems.Add("the window did not grow for the request field and message (" +
                    hiddenHeight + " -> " + win.ActualHeight + ")");
            if (!Inside(win, create))
                problems.Add("the create button is clipped with the request field and success message showing");
            if (!Inside(win, ownerPhone))
                problems.Add("the merchant-phone box is clipped with the request field and success message showing");
            var successShot = Path.Combine(outDir, "create-shop-window-request-success.png");
            Save(win, successShot);
            Console.WriteLine("screenshot: " + successShot + " (" + new FileInfo(successShot).Length + " bytes)");

            win.Close();
        }

        /// <summary>True when the control's rendered box lies inside the window's own bounds.
        /// Both corners are transformed and bounded: in a right-to-left layout the
        /// element's (0,0) corner is its top-RIGHT, so a one-corner check reports
        /// the right-hand button as clipped when it is fully on screen.</summary>
        private static bool Inside(Window window, FrameworkElement element)
        {
            var transform = element.TransformToAncestor(window);
            var a = transform.Transform(new Point(0, 0));
            var b = transform.Transform(new Point(element.ActualWidth, element.ActualHeight));
            var left = Math.Min(a.X, b.X);
            var top = Math.Min(a.Y, b.Y);
            var right = Math.Max(a.X, b.X);
            var bottom = Math.Max(a.Y, b.Y);
            return left >= -1 && top >= -1 &&
                right <= window.ActualWidth + 1 &&
                bottom <= window.ActualHeight + 1;
        }

        /// <summary>Layout diagnostics for the create-shop window: what the window
        /// and each card child desire, so a sizing failure names its element.</summary>
        private static void LogLayout(Window win)
        {
            Console.WriteLine("layout: window actual " + win.ActualWidth + "x" + win.ActualHeight +
                " desired " + win.DesiredSize.Width + "x" + win.DesiredSize.Height);
            var grid = win.Content as Grid;
            if (grid == null) return;
            foreach (UIElement child in grid.Children)
            {
                var fe = child as FrameworkElement;
                if (fe != null)
                    Console.WriteLine("layout: grid child " + fe.GetType().Name + " desired " +
                        fe.DesiredSize.Width + "x" + fe.DesiredSize.Height + " actual " + fe.ActualWidth + "x" + fe.ActualHeight);
                var border = child as Border;
                var stack = border != null ? border.Child as StackPanel : null;
                if (stack == null) continue;
                foreach (UIElement item in stack.Children)
                {
                    var f = item as FrameworkElement;
                    if (f != null)
                        Console.WriteLine("layout: card child " + f.GetType().Name + " " + (f.Name ?? "") + " desired " +
                            f.DesiredSize.Width + "x" + f.DesiredSize.Height + " actual " + f.ActualWidth + "x" + f.ActualHeight +
                            " visibility " + f.Visibility);
                }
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
