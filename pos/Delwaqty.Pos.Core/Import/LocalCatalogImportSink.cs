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
    /// This sink writes THIS DEVICE first: a created product is published by the
    /// launch sweep (#1848), an update to a platform product stays local until its
    /// push lands, and the screens say which is which. What it writes must survive
    /// the sync pull that runs on
    /// every launch - a created product gets a "local-" id (the prefix a full pull never
    /// removes, same as ProductCreator's offline items), and an update records the fields
    /// it filled in as the row's ImportOverride, which a pull re-applies instead of
    /// reverting and which keeps the row when the server does not return it.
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
            // The prefix is the survival rule, not a naming taste: a full pull
            // removes every cached id the server does not return except "local-"
            // ones, and an imported product is by definition not on the server
            // yet. Enforce it here so no id source can mint a product the first
            // restart deletes.
            if (string.IsNullOrEmpty(id) || !id.StartsWith("local-", StringComparison.Ordinal))
                id = "local-" + (string.IsNullOrEmpty(id) ? Guid.NewGuid().ToString("N") : id);
            var product = ToProduct(id, row, null);
            var picture = StorePicture(row);
            if (picture != null) product.ImageUrl = picture;
            product.ImportOverride = ImportOverride.Merge(null, CreatedFields(product));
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
            // Record exactly the fields this row filled in: a pull re-applies
            // them over the server's older values instead of reverting the
            // import silently, and a field the file left blank stays the
            // server's to change.
            product.ImportOverride = ImportOverride.Merge(existing.ImportOverride, FilledFields(row, product));
            _cache.Upsert(product);
        }

        /// <summary>Every value a created product carries, as its import override.</summary>
        private static Dictionary<string, object> CreatedFields(RetailProduct p)
        {
            var fields = new Dictionary<string, object>
            {
                { "price", p.Price },
                { "stock", p.Stock },
                { "available", p.Available },
            };
            if (p.Name != null) fields["name"] = p.Name;
            if (p.NameAr != null) fields["name_ar"] = p.NameAr;
            if (p.Category != null) fields["category"] = p.Category;
            if (p.Unit != null) fields["unit"] = p.Unit;
            if (p.Barcode != null) fields["barcode"] = p.Barcode;
            if (p.Sku != null) fields["sku"] = p.Sku;
            if (p.ImageUrl != null) fields["image_url"] = p.ImageUrl;
            if (p.CompareAtPrice != null) fields["compare_at_price"] = p.CompareAtPrice;
            if (p.IsMedicine) fields["is_medicine"] = true;
            return fields;
        }

        /// <summary>The fields an update row actually filled in (blank = untouched).</summary>
        private static Dictionary<string, object> FilledFields(ImportRow row, RetailProduct p)
        {
            var fields = new Dictionary<string, object>();
            if (row.NameEn != null) fields["name"] = p.Name;
            if (row.NameAr != null) fields["name_ar"] = p.NameAr;
            if (row.Category != null) fields["category"] = p.Category;
            if (row.Unit != null) fields["unit"] = p.Unit;
            if (row.Barcode != null) fields["barcode"] = p.Barcode;
            if (row.Sku != null) fields["sku"] = p.Sku;
            if (row.ImageRef != null) fields["image_url"] = p.ImageUrl;
            if (row.Price != null) fields["price"] = p.Price;
            if (row.CompareAtPrice != null) fields["compare_at_price"] = p.CompareAtPrice;
            if (row.Stock != null) fields["stock"] = p.Stock;
            if (row.Available != null) fields["available"] = p.Available;
            if (row.IsMedicine) fields["is_medicine"] = true;
            return fields;
        }

        private static CatalogProductRecord ToRecord(RetailProduct p)
        {
            return new CatalogProductRecord
            {
                Id = p.Id, Name = p.Name, NameAr = p.NameAr, Category = p.Category, Unit = p.Unit,
                Barcode = p.Barcode, Sku = p.Sku, ImageUrl = p.ImageUrl, Price = p.Price,
                CompareAtPrice = p.CompareAtPrice, Stock = p.Stock, Available = p.Available,
                IsMedicine = p.IsMedicine,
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
            // A medicine row lands flagged; the import never clears a
            // flag the catalogue already holds.
            if (row.IsMedicine) p.IsMedicine = true;
            return p;
        }
    }
}
