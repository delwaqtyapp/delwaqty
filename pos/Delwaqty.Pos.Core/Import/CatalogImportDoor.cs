using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace Delwaqty.Pos.Core.Import
{
    /// <summary>
    /// The import door: the screen's whole job in one place, so the preview it shows and the apply
    /// it offers are the same sink's answer. A door that previews one catalogue and applies to
    /// another is the defect this class exists to make impossible: the shop is shown a file that
    /// will be kept, and then something else keeps it.
    /// </summary>
    public sealed class CatalogImportDoor
    {
        private readonly ICatalogImportSink _sink;
        private readonly Func<bool> _applyAllowed;

        /// <param name="applyAllowed">
        /// Licence gate for the write, re-asked at Apply time (not at
        /// preview, and not cached from when the window opened): a licence
        /// that lapses while the shop reads the preview must still stop
        /// the import. Null keeps the old ungated door for callers with no
        /// licence context (tests, smoke); the till always passes its gate.
        /// </param>
        public CatalogImportDoor(ICatalogImportSink sink, Func<bool> applyAllowed = null)
        {
            if (sink == null) throw new ArgumentNullException("sink");
            _sink = sink;
            _applyAllowed = applyAllowed;
        }

        /// <summary>The one catalogue both surfaces read.</summary>
        public ICatalogImportSink Sink { get { return _sink; } }

        /// <summary>
        /// The folder the shop picked its pictures from. The door hands it to the sink before apply,
        /// so the picture that lands in the catalogue is the till's own copy rather than a name that
        /// points at a folder on this machine.
        /// </summary>
        public string PicturesFolder
        {
            get { return _picturesFolder; }
            set
            {
                _picturesFolder = value;
                var local = _sink as LocalCatalogImportSink;
                if (local != null) local.PicturesFolder = value;
            }
        }
        private string _picturesFolder;

        /// <summary>What the file would do to this catalogue, asked of the catalogue itself.</summary>
        public ImportPreview Preview(string csvText, ImportOptions options)
        {
            return CatalogImportRunner.PreviewWithSink(csvText, _sink, options);
        }

        /// <summary>Do it - through the same sink the preview asked.</summary>
        public ImportResult Apply(ImportPreview preview, bool acceptPartial)
        {
            if (preview == null) throw new ArgumentNullException("preview");
            if (_applyAllowed != null && !_applyAllowed())
            {
                // Locked licence: write nothing, say why in the result the
                // window already renders (Applied=false + SkippedReasons).
                var refused = new ImportResult { Applied = false };
                refused.SkippedReasons.Add(
                    "LICENSE_LOCKED: الاشتراك موقوف أو منتهي — الاستيراد متوقف لحد التجديد، ومفيش حاجة اتحفظت");
                return refused;
            }
            return CatalogImportRunner.Apply(preview, _sink, acceptPartial);
        }

        /// <summary>
        /// The pictures in the folder the shop picked, by file name, in a stable order so the same
        /// folder previews the same way twice.
        /// </summary>
        public static IList<string> PicturesIn(string folder)
        {
            if (string.IsNullOrWhiteSpace(folder) || !Directory.Exists(folder)) return null;
            var names = new List<string>();
            foreach (var path in Directory.GetFiles(folder))
            {
                var ext = Path.GetExtension(path).ToLowerInvariant();
                if (ext == ".jpg" || ext == ".jpeg" || ext == ".png" || ext == ".bmp" || ext == ".gif" || ext == ".webp")
                    names.Add(Path.GetFileName(path));
            }
            names.Sort(StringComparer.OrdinalIgnoreCase);
            return names;
        }

        /// <summary>
        /// The file, read the way Excel writes it: UTF-8, with or without a byte-order mark. Any
        /// other encoding is refused in words the shop can act on, because a file read in the wrong
        /// encoding turns every Arabic name into nonsense, and a preview of nonsense is worse than
        /// no preview: the shop would approve a file it cannot read.
        /// </summary>
        public static string Read(string path)
        {
            if (string.IsNullOrWhiteSpace(path)) throw new ImportFileUnreadable("اختار ملف الأول");
            byte[] bytes;
            try { bytes = File.ReadAllBytes(path); }
            catch (Exception ex) { throw new ImportFileUnreadable("مش قادرين نقرا الملف: " + ex.Message); }
            if (bytes.Length == 0) throw new ImportFileUnreadable("الملف فاضي");
            var start = (bytes.Length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) ? 3 : 0;
            try
            {
                return new UTF8Encoding(false, true).GetString(bytes, start, bytes.Length - start);
            }
            catch (DecoderFallbackException)
            {
                throw new ImportFileUnreadable(
                    "الملف مش متحفظ بترميز UTF-8، فالأسماء العربية هتطلع مشوّشة. احفظه من إكسل بصيغة "
                    + "\"CSV UTF-8\" وجرّب تاني");
            }
        }
    }

    /// <summary>A file the door will not read, with the sentence the shop is shown.</summary>
    public sealed class ImportFileUnreadable : Exception
    {
        public ImportFileUnreadable(string message) : base(message) { }
    }
}
