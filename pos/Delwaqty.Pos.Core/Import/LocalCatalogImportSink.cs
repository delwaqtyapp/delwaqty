using System;
using System.Collections.Generic;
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

        public LocalCatalogImportSink(RetailCatalogCache cache) : this(cache, null) { }

        /// <summary>
        /// <paramref name="newId"/> supplies the id of a product the import creates. The default is
        /// a new guid; a test passes its own so an id it asserts on is the id it chose.
        /// </summary>
        public LocalCatalogImportSink(RetailCatalogCache cache, Func<string> newId)
        {
            if (cache == null) throw new ArgumentNullException("cache");
            _cache = cache;
            _newId = newId ?? (() => Guid.NewGuid().ToString());
        }

        /// <summary>The till's catalogue has nowhere to put the five pharmacy columns, so a pharmacy
        /// file is refused rather than imported with five columns dropped.</summary>
        public bool SupportsPharmacyColumns { get { return false; } }

        /// <summary>It holds a picture link, not a file: a picture from the images folder is refused
        /// until the copy into the device exists (the storage push, its own change).</summary>
        public bool SupportsPictureFiles { get { return false; } }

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
            _cache.Upsert(ToProduct(id, row, null));
            return id;
        }

        public void Update(string productId, ImportRow row)
        {
            var existing = _cache.ById(productId);
            if (existing == null)
                throw new InvalidOperationException("product " + productId + " is not in the local catalogue");
            _cache.Upsert(ToProduct(productId, row, existing));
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
