using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using Delwaqty.Pos.Core.Licensing;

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
        private readonly Func<PharmacyLicenseState> _pharmacyLicenseProvider;
        private readonly Func<DateTimeOffset> _clock;

        public CatalogImportDoor(ICatalogImportSink sink)
            : this(sink, null, null)
        {
        }

        /// <summary>
        /// The door with the shop's license verdict behind it: the same
        /// verdict judges the preview and is re-read at apply, so the
        /// screen cannot preview under one approval and write under
        /// another. A door with no provider stands for a till with no
        /// approved proof — medicine refused, grocery untouched.
        /// </summary>
        public CatalogImportDoor(ICatalogImportSink sink,
            Func<PharmacyLicenseState> pharmacyLicenseProvider, Func<DateTimeOffset> clock = null)
        {
            if (sink == null) throw new ArgumentNullException("sink");
            _sink = sink;
            _pharmacyLicenseProvider = pharmacyLicenseProvider;
            _clock = clock;
        }

        private PharmacyLicenseState LicenseNow()
        {
            try { return _pharmacyLicenseProvider != null ? _pharmacyLicenseProvider() : null; }
            catch { return null; }
        }

        private DateTimeOffset Now()
        {
            try { return _clock != null ? _clock() : DateTimeOffset.UtcNow; }
            catch { return DateTimeOffset.UtcNow; }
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
            var opts = options ?? new ImportOptions();
            if (opts.PharmacyLicenseProvider == null)
                opts.PharmacyLicenseProvider = _pharmacyLicenseProvider;
            if (opts.Clock == null) opts.Clock = _clock;
            return CatalogImportRunner.PreviewWithSink(csvText, _sink, opts);
        }

        /// <summary>Do it - through the same sink the preview asked.</summary>
        public ImportResult Apply(ImportPreview preview, bool acceptPartial)
        {
            if (preview == null) throw new ArgumentNullException("preview");
            return CatalogImportRunner.Apply(preview, _sink, acceptPartial, LicenseNow(), Now());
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
