using System;
using System.Collections.Generic;
using System.IO;
using Delwaqty.Pos.Core.Catalog;

namespace Delwaqty.Pos.Core.Import
{
    /// <summary>
    /// The import's first real user: it writes applied rows into the till's own catalogue, in one
    /// transaction, and reads that catalogue back for the re-read apply does before it writes.
    ///
    /// This sink is the catalogue the cashier has today, which has nowhere to put the five
    /// pharmacy columns - so it is the sink for a shop whose import already refused a pharmacy
    /// file. It answers false to both capabilities, so a pharmacy row and a picture that lives in
    /// the images folder are refused before they reach it.
    /// </summary>
    public sealed class LocalCatalogImportSink : ICatalogImportSink
    {
        private readonly RetailCatalogCache _cache;
        private readonly Func<string> _newId;

        public LocalCatalogImportSink(RetailCatalogCache cache) : this(cache, null, null) { }

        /// <summary>
        /// <paramref name="newId"/> supplies the id of a product the import creates. The default is
        /// a "local-" id: the import writes the till's catalogue first, and a local- id is the
        /// mark the publish sweep (LocalDataAdoption.UnpublishedProducts) and the full pull
        /// (PullApplier) both read - the sweep creates the product on the platform under the
        /// shop, where the customer app reads it, and the pull leaves it alone until then.
        /// A plain guid would read as a server id nobody issued: never published, and deleted
        /// from the till by the first full pull. A test passes its own id so an id it asserts
        /// on is the id it chose.
        /// </summary>
        public LocalCatalogImportSink(RetailCatalogCache cache, Func<string> newId) : this(cache, newId, null) { }

        /// <summary>
        /// <paramref name="pictureStore"/> is where copies of the shop's pictures are kept. The default
        /// is this device's own folder; a test passes its own so it asserts on a path it can clean up.
        /// </summary>
        public LocalCatalogImportSink(RetailCatalogCache cache, Func<string> newId, string pictureStore)
        {
            if (cache == null) throw new ArgumentNullException("cache");
            _cache = cache;
            _newId = newId ?? (() => "local-" + Guid.NewGuid().ToString("N"));
            _pictureStore = string.IsNullOrEmpty(pictureStore) ? PictureStore : pictureStore;
        }

        private readonly string _pictureStore;

        /// <summary>Where this sink keeps its copies, so a caller can say where they went.</summary>
        public string PictureStorePath { get { return _pictureStore; } }

        /// <summary>The till's catalogue has nowhere to put the five pharmacy columns, so a pharmacy
        /// file is refused rather than imported with five columns dropped.</summary>
        public bool SupportsPharmacyColumns { get { return false; } }

        /// <summary>
        /// The till keeps its own copy of a picture the shop imported from a folder, and stores the
        /// path of that copy. A bare file name would be a picture with no home: the folder the shop
        /// picked is a folder on the till, and the merchant may move it, rename it or import from a
        /// USB stick that is not there tomorrow. The copy is what survives.
        /// </summary>
        public bool SupportsPictureFiles { get { return true; } }

        /// <summary>
        /// Where the pictures the shop picked are read from, set by the door before apply. Null when
        /// the shop picked no folder - and then no row carries a file picture, because the preview
        /// warned about each one instead of promising a copy that could not happen.
        /// </summary>
        public string PicturesFolder { get; set; }

        /// <summary>Where the till keeps its copy of a picture: this device's local application data.</summary>
        public static string PictureStore
        {
            get
            {
                return Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "Delwaqty", "CatalogImages");
            }
        }

        /// <summary>
        /// The path to store for this row's picture: the copy's path when the row's picture came from
        /// the shop's folder, the link itself when it came from an https cell, and null when the row
        /// has no picture. A copy that fails throws, so the row is not written with a name that points
        /// nowhere: apply rolls the whole file back and the shop is told nothing changed.
        /// </summary>
        private string StorePicture(ImportRow row)
        {
            if (row.ImageRef == null) return null;
            var fromFolder = row.ImageSource == "file" || row.ImageSource == "barcode-file" || row.ImageSource == "sku-file";
            if (!fromFolder) return row.ImageRef;
            if (string.IsNullOrEmpty(PicturesFolder))
                throw new InvalidOperationException(
                    "the picture \"" + row.ImageRef + "\" came from a folder and the sink was given none");
            var from = Path.Combine(PicturesFolder, row.ImageRef);
            if (!File.Exists(from))
                throw new InvalidOperationException("the picture is no longer in the folder: " + row.ImageRef);
            Directory.CreateDirectory(_pictureStore);
            var to = Path.Combine(_pictureStore, row.ImageRef);
            try { File.Copy(from, to, true); }
            catch (Exception ex)
            {
                throw new InvalidOperationException(
                    "the picture could not be kept with the till: " + row.ImageRef + " (" + ex.Message + ")", ex);
            }
            return to;
        }

        public IList<CatalogProductRecord> ReadAll()
        {
            var list = new List<CatalogProductRecord>();
            foreach (var p in _cache.All()) list.Add(ToRecord(p));
            return list;
        }

        public void Begin() { _cache.Begin(); }
        public void Commit() { _cache.Commit(); }
        public void Rollback() { _cache.Rollback(); }

        public string Create(ImportRow row)
        {
            var id = _newId();
            var product = ToProduct(id, row, null);
            var picture = StorePicture(row);
            if (picture != null) product.ImageUrl = picture;
            _cache.Upsert(product);
            return id;
        }

        public void Update(string productId, ImportRow row)
        {
            var existing = _cache.ById(productId);
            if (existing == null)
                throw new InvalidOperationException("product " + productId + " is not in the local catalogue");
            var product = ToProduct(productId, row, existing);
            var picture = StorePicture(row);
            if (picture != null) product.ImageUrl = picture;
            _cache.Upsert(product);
        }

        private static CatalogProductRecord ToRecord(RetailProduct p)
        {
            return new CatalogProductRecord
            {
                Id = p.Id, Name = p.Name, NameAr = p.NameAr, Category = p.Category, Unit = p.Unit,
                Barcode = p.Barcode, Sku = p.Sku, ImageUrl = p.ImageUrl, Price = p.Price,
                CompareAtPrice = p.CompareAtPrice, Stock = p.Stock, Available = p.Available,
            };
        }

        /// <summary>
        /// The product the row describes, written over the one already there. A blank cell leaves
        /// its column alone, exactly as the preview promised - and a new product whose stock cell
        /// was blank keeps stock untracked rather than claiming zero.
        /// </summary>
        private static RetailProduct ToProduct(string id, ImportRow row, RetailProduct existing)
        {
            var p = existing ?? new RetailProduct { Id = id, Available = true };
            if (existing == null) p.Stock = row.StockUntracked ? (decimal?)null : row.Stock;
            if (row.NameAr != null) p.NameAr = row.NameAr;
            if (row.NameEn != null) p.Name = row.NameEn;
            if (row.Category != null) p.Category = row.Category;
            if (row.Unit != null) p.Unit = row.Unit;
            if (row.Barcode != null) p.Barcode = row.Barcode;
            if (row.Sku != null) p.Sku = row.Sku;
            if (row.ImageRef != null) p.ImageUrl = row.ImageRef;
            if (row.Price != null) p.Price = row.Price.Value;
            if (row.CompareAtPrice != null) p.CompareAtPrice = row.CompareAtPrice;
            if (row.Stock != null) p.Stock = row.Stock;
            if (row.Available != null) p.Available = row.Available.Value;
            return p;
        }
    }
}
