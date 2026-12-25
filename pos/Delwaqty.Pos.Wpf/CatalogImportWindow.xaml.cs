using System;
using System.Collections.Generic;
using System.IO;
using System.Windows;
using System.Windows.Media;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Import;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// The import door. One window, one file, one catalogue: the preview and the import are the
    /// same door over the same sink, so what the shop approves is what gets written. Every row is
    /// shown with its line number and what will happen to it, refusals carry the reason in the
    /// shop's own words, and a picture that will not be stored is named before the import runs.
    /// </summary>
    public partial class CatalogImportWindow : Window
    {
        private readonly CatalogImportDoor _door;
        private string _filePath;
        private string _folderPath;
        private ImportPreview _preview;

        /// <summary>True when this window wrote something, so the caller refreshes its lists.</summary>
        public bool Imported { get; private set; }

        public CatalogImportWindow(RetailCatalogCache cache,
            Func<Delwaqty.Pos.Core.Licensing.PharmacyLicenseState> pharmacyLicenseProvider = null)
        {
            InitializeComponent();
            // The till's own catalogue, and the only one this door can write.
            // Medicine rows at this door follow the same license verdict as
            // the till: the door re-reads it at apply, so a proof revoked
            // while this window sat open refuses the write.
            _door = new CatalogImportDoor(new LocalCatalogImportSink(cache), pharmacyLicenseProvider);
        }

        /// <summary>
        /// Open a file as if it had been picked. The button and the CI smoke test both come
        /// through here, so what CI renders is the screen a shop gets.
        /// </summary>
        public void OpenFile(string path)
        {
            _filePath = path;
            FileText.Text = "الملف: " + (path == null ? "" : Path.GetFileName(path));
            ClearPreview();
            RunPreview();
        }

        /// <summary>Point the import at a pictures folder, as if it had been picked.</summary>
        public void OpenPictures(string folder)
        {
            _folderPath = folder;
            var names = CatalogImportDoor.PicturesIn(folder);
            FolderText.Text = "فولدر الصور: " + (folder ?? "")
                + " (" + (names == null ? 0 : names.Count) + " صورة)";
            ClearPreview();
            RunPreview();
        }

        /// <summary>The rows the preview list is showing, for the CI smoke test.</summary>
        public int ShownRowCount { get { return _preview == null ? 0 : _preview.Rows.Count; } }

        private void PickFile_Click(object sender, RoutedEventArgs e)
        {
            var dlg = new Microsoft.Win32.OpenFileDialog
            {
                Title = "اختار ملف الأصناف",
                Filter = "ملفات CSV (*.csv)|*.csv|كل الملفات (*.*)|*.*",
                CheckFileExists = true,
            };
            if (dlg.ShowDialog(this) != true) return;
            OpenFile(dlg.FileName);
        }

        private void PickFolder_Click(object sender, RoutedEventArgs e)
        {
            var dlg = new Microsoft.Win32.OpenFolderDialog { Title = "اختار فولدر الصور" };
            if (dlg.ShowDialog(this) != true) return;
            OpenPictures(dlg.FolderName);
        }

        private void Preview_Click(object sender, RoutedEventArgs e)
        {
            RunPreview();
        }

        private void ClearPreview()
        {
            _preview = null;
            RowsList.ItemsSource = null;
            SummaryText.Text = "";
            CountsText.Text = "";
            WarningText.Text = "";
            StatusText.Text = "";
            AcceptPartialCheck.Visibility = Visibility.Collapsed;
            AcceptPartialCheck.IsChecked = false;
            ApplyButton.IsEnabled = false;
        }

        private void RunPreview()
        {
            if (_filePath == null) { StatusText.Text = "اختار ملف الأصناف الأول"; return; }
            string text;
            try
            {
                text = CatalogImportDoor.Read(_filePath);
            }
            catch (ImportFileUnreadable ex)
            {
                ClearPreview();
                StatusText.Text = ex.Message;
                return;
            }

            ImportOptions options = null;
            _door.PicturesFolder = _folderPath;
            if (_folderPath != null)
            {
                var pictures = CatalogImportDoor.PicturesIn(_folderPath);
                if (pictures != null && pictures.Count > 0) options = new ImportOptions { ImageFiles = pictures };
            }

            try
            {
                _preview = _door.Preview(text, options);
            }
            catch (Exception ex)
            {
                ClearPreview();
                LogFailure(ex);
                StatusText.Text = "الملف مش مفهوم. " + FailureInArabic(ex.Message);
                return;
            }

            ShowPreview();
        }

        private void ShowPreview()
        {
            var rows = new List<RowView>();
            foreach (var row in _preview.Rows)
            {
                var view = new RowView { Line = row.Line };
                if (row.State == ImportRowState.Rejected)
                {
                    view.State = "مرفوض";
                    view.StateBrush = new SolidColorBrush(Color.FromRgb(0xC6, 0x28, 0x28));
                }
                else if (row.State == ImportRowState.New)
                {
                    view.State = "جديد";
                    view.StateBrush = new SolidColorBrush(Color.FromRgb(0x2E, 0x7D, 0x32));
                }
                else if (row.State == ImportRowState.Update)
                {
                    view.State = "تعديل";
                    view.StateBrush = new SolidColorBrush(Color.FromRgb(0x15, 0x65, 0xC0));
                }
                else
                {
                    view.State = "مفيش تغيير";
                    view.StateBrush = new SolidColorBrush(Color.FromRgb(0x60, 0x60, 0x60));
                }

                view.Title = string.IsNullOrEmpty(row.NameAr) ? (row.Barcode ?? "(من غير اسم)") : row.NameAr;
                view.Detail = row.State == ImportRowState.Rejected
                    ? row.Reason
                    : Describe(row);
                view.Warning = row.Warning;
                rows.Add(view);
            }
            RowsList.ItemsSource = rows;

            var parts = new List<string>();
            if (_preview.NewCount > 0) parts.Add(_preview.NewCount + " صنف جديد");
            if (_preview.UpdateCount > 0) parts.Add(_preview.UpdateCount + " تعديل");
            if (_preview.UnchangedCount > 0) parts.Add(_preview.UnchangedCount + " مفيش تغيير");
            if (_preview.RejectedCount > 0) parts.Add(_preview.RejectedCount + " مرفوض");
            SummaryText.Text = parts.Count == 0 ? "الملف مفيهوش صفوف" : string.Join("، ", parts);

            if (_preview.PharmacyColumns.Count > 0)
            {
                // A pharmacy file cannot be kept whole by this catalogue, so the door refuses it
                // rather than importing it with five columns dropped.
                WarningText.Text = "الملف فيه أعمدة صيدلية (" + string.Join("، ", _preview.PharmacyColumns)
                    + ") والكاشير مش بيخزنها، فالملف مش هيتستورد.";
            }
            else WarningText.Text = "";

            // One line per fact, because a single total cannot tell the shop which rows it means.
            // The picture count is the rows that will actually be written. A row the preview calls
            // unchanged writes nothing, so counting it here would promise a copy that does not
            // happen - and on a repeat import of the same file that is every row, so the sentence
            // would say the whole folder is about to be copied again when nothing moves.
            var notes = new List<string>();
            // First, because it is the one note that says something the shop's data lost. It names
            // the column rather than refusing the file: a typo'd header must not cost the shop the
            // whole import, and a clean-looking preview over a dropped column is the defect this
            // line exists to end.
            if (_preview.HasUnimportedColumns)
            {
                if (_preview.UnknownColumns.Count > 0)
                    notes.Add("أعمدة في الملف الكاشير مش بيعرفها ومش هتتستورد: " + UpTo(_preview.UnknownColumns, 5)
                        + ". لو دي بيانات محتاجها، صلّح اسم العمود في الملف واستورد تاني.");
                if (_preview.DuplicateColumns.Count > 0)
                    notes.Add("أعمدة مكررة في الملف، وأول نسخة بس هي اللي بتتقرأ: " + UpTo(_preview.DuplicateColumns, 5)
                        + ". القيم اللي في النسخة التانية مش هتتستورد.");
            }
            var pictures = 0;
            foreach (var row in _preview.Rows)
            {
                if (row.ImageRef == null) continue;
                if (row.State != ImportRowState.New && row.State != ImportRowState.Update) continue;
                if (row.ImageSource == "file" || row.ImageSource == "barcode-file" || row.ImageSource == "sku-file")
                    pictures++;
            }
            if (pictures > 0)
                notes.Add(pictures + " صورة هتتنسخ مع الكاشير وتبقى في جهازه");
            if (_preview.NewWithNoPicture > 0)
                notes.Add(_preview.NewWithNoPicture + " صنف جديد هيتحفظ من غير صورة");
            if (_preview.NewWithoutStock > 0)
                notes.Add(_preview.NewWithoutStock
                    + " صنف هيتحفظ من غير ما نتتبع مخزونه، لأن خانة المخزون فاضية. تقدر تظبطه بعدين من شاشة الأصناف.");
            if (_preview.NewCategories.Count > 0)
                notes.Add("تصنيفات جديدة: " + UpTo(_preview.NewCategories, 5));
            CountsText.Text = string.Join("\n", notes);

            // A rejected row stops the whole file unless the shop says otherwise. The choice is the
            // shop's, made here on the preview - apply does not re-litigate it.
            if (_preview.RejectedCount > 0 && (_preview.NewCount + _preview.UpdateCount) > 0)
            {
                AcceptPartialCheck.Visibility = Visibility.Visible;
                AcceptPartialCheck.Content = "استورد " + (_preview.NewCount + _preview.UpdateCount)
                    + " صنف سليم، وسيب " + _preview.RejectedCount + " مرفوض";
            }
            else
            {
                AcceptPartialCheck.Visibility = Visibility.Collapsed;
                AcceptPartialCheck.IsChecked = false;
            }

            RefreshApplyButton();
            if (_preview.RejectedCount > 0 && _preview.PharmacyColumns.Count == 0)
            {
                StatusText.Text = "الملف فيه " + _preview.RejectedCount
                    + " صفوف مرفوضة. صلّحهم، أو علّم على استيراد الصفوف السليمة.";
            }
            else if (_preview.PharmacyColumns.Count == 0 && (_preview.NewCount + _preview.UpdateCount) > 0)
            {
                StatusText.Text = "راجع الصفوف، ولو كله تمام اضغط استيراد.";
            }
            else StatusText.Text = "";
        }

        private void RefreshApplyButton()
        {
            var willWrite = _preview != null && (_preview.NewCount + _preview.UpdateCount) > 0;
            var needsChoice = _preview != null && _preview.RejectedCount > 0;
            var partialOk = !needsChoice || AcceptPartialCheck.IsChecked == true;
            ApplyButton.IsEnabled = _preview != null
                && _preview.PharmacyColumns.Count == 0
                && willWrite
                && partialOk;
        }

        private void AcceptPartial_Changed(object sender, RoutedEventArgs e)
        {
            RefreshApplyButton();
        }

        /// <summary>Closing the window cancels: nothing is written until استيراد is pressed, so the
        /// word the shopkeeper is looking for and the X in the corner are the same act.</summary>
        private void Cancel_Click(object sender, RoutedEventArgs e)
        {
            Close();
        }

        /// <summary>
        /// The runner refuses in sentences written for us, not for the shop. An English sentence
        /// inside an Arabic error reads as the program breaking rather than the file being wrong,
        /// and a merchant who cannot say what went wrong cannot fix his file - so the known
        /// refusals get the shop's words and the raw text goes to the log for whoever has to
        /// diagnose it. Nothing is hidden; the raw message is one file away.
        /// </summary>
        private static string FailureInArabic(string raw)
        {
            raw = raw ?? "";
            if (raw.Contains("a rejected row and a partial import was not accepted"))
                return "الملف فيه صفوف مرفوضة ومفيش حاجة اتحفظت. صلّحهم، أو علّم على استيراد الصفوف السليمة.";
            if (raw.Contains("carries data this catalogue cannot keep"))
                return "الملف فيه بيانات الكاشير مش بيخزنها، ومفيش حاجة اتحفظت.";
            if (raw.Contains("is no longer in the catalogue"))
                return "صنف في الملف مش موجود في الكاشير دلوقتي، ومفيش حاجة اتحفظت. اعمل معاينة تاني.";
            if (raw.Contains("the catalogue changed since the preview"))
                return "الأصناف اتغيرت بعد المعاينة ومفيش حاجة اتحفظت. اعمل معاينة تاني.";
            return "حصلت مشكلة والملف مش مفهوم. جرّب تفتحه في Excel وتحفظه CSV UTF-8، ولو المشكلة فضلت كلّم الدعم.";
        }

        /// <summary>The raw failure, for us rather than for the shop.</summary>
        private static void LogFailure(Exception ex)
        {
            try
            {
                var dir = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Delwaqty");
                Directory.CreateDirectory(dir);
                File.AppendAllText(Path.Combine(dir, "import-errors.log"),
                    DateTimeOffset.Now.ToString("O") + "  " + ex.GetType().Name + ": " + ex.Message
                    + Environment.NewLine);
            }
            catch
            {
                // A log that cannot be written must not take the message the shop needs with it.
            }
        }

        /// <summary>The first few names of a list, and a count of the rest, so a long catalogue does not
        /// turn the preview into a wall of category names.</summary>
        private static string UpTo(List<string> names, int max)
        {
            var shown = new List<string>();
            for (int i = 0; i < names.Count && i < max; i++) shown.Add(names[i]);
            var text = string.Join("، ", shown);
            if (names.Count > max) text += "، و" + (names.Count - max) + " كمان";
            return text;
        }

        private static string Describe(ImportRow row)
        {
            var bits = new List<string>();
            if (row.Price.HasValue) bits.Add("السعر " + MoneyText.Money(row.Price.Value));
            if (!string.IsNullOrEmpty(row.Unit)) bits.Add("الوحدة " + row.Unit);
            if (row.Stock.HasValue) bits.Add("المخزون " + row.Stock.Value.ToString("0.###"));
            else if (row.StockUntracked) bits.Add("مخزون مفتوح");
            if (!string.IsNullOrEmpty(row.Category)) bits.Add(row.Category);
            return string.Join(" · ", bits);
        }

        /// <summary>
        /// What apply did, in one line the shop can check against the file: every outcome is
        /// named, including the rows that were skipped - a success line that omits them reads
        /// as though the whole file landed.
        /// </summary>
        private static string ResultText(ImportResult result)
        {
            var parts = new List<string>
            {
                result.Created + " صنف جديد",
                result.Updated + " تعديل",
                result.Unchanged + " زي ما هو",
            };
            if (result.Adopted > 0)
                parts.Add(result.Adopted + " صنف كان موجود فاتظبط مكانه");
            if (result.UpdatedOverChange > 0)
                parts.Add(result.UpdatedOverChange + " تعديل فوق تغيير حصل بعد المعاينة");
            if (result.Skipped > 0)
                parts.Add(result.Skipped + " صف اتساب");
            return "تم: " + string.Join("، ", parts) +
                ". الأصناف الجديدة هتتنشر للمنصة مع التشغيل الجاى، والتعديلات على أصناف موجودة محفوظة على الجهاز ده بس لحد ما تترفع.";
        }

        private void Apply_Click(object sender, RoutedEventArgs e)
        {
            if (_preview == null) return;
            var toWrite = _preview.NewCount + _preview.UpdateCount;
            var acceptPartial = AcceptPartialCheck.IsChecked == true;
            var question = "هيتحفظ " + toWrite + " صنف في الكاشير. الأصناف الجديدة هتتنشر للمنصة مع التشغيل الجاى، وتعديلات الأصناف الموجودة هتفضل على الجهاز ده لحد الرفع.";
            if (acceptPartial && _preview.RejectedCount > 0)
                question += " و" + _preview.RejectedCount + " صفوف مرفوضة مش هتتحفظ.";
            question += " تحب نكمل؟";
            var answer = MessageBox.Show(this, question,
                "استيراد الأصناف", MessageBoxButton.YesNo, MessageBoxImage.Question);
            if (answer != MessageBoxResult.Yes) return;

            ImportResult result;
            try
            {
                result = _door.Apply(_preview, acceptPartial);
            }
            catch (Exception ex)
            {
                LogFailure(ex);
                StatusText.Text = "الاستيراد وقف ومفيش حاجة اتغيرت. " + FailureInArabic(ex.Message);
                return;
            }

            if (!result.Applied)
            {
                StatusText.Text = "مفيش حاجة اتحفظت. " + (result.SkippedReasons.Count > 0
                    ? "السبب: " + result.SkippedReasons[0]
                    : "الملف فيه صفوف مرفوضة، صلّحها وجرّب تاني.");
                return;
            }

            Imported = true;
            StatusText.Text = ResultText(result);
            // Show the catalogue as it stands now: the same rows, re-read, should all read as
            // "no change" - the proof to the shop that the file landed once and not twice.
            RunPreview();
            StatusText.Text = ResultText(result);
        }

        /// <summary>One row as the list shows it: the line in the file, what happens, and why.</summary>
        private sealed class RowView
        {
            public int Line { get; set; }
            public string State { get; set; }
            public Brush StateBrush { get; set; }
            public string Title { get; set; }
            public string Detail { get; set; }
            public string Warning { get; set; }
        }
    }
}
