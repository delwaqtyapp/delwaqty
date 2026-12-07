namespace Delwaqty.Pos.Core.Catalog
{
    /// <summary>
    /// One row of a retail merchant's own products table, cached locally for
    /// offline lookup. Mirrors the `products` array of cashier_sync_pull, plus the
    /// columns a catalogue import fills and the sync does not carry yet.
    /// </summary>
    public sealed class RetailProduct
    {
        public string Id;
        public string Name;
        public string NameAr;
        public decimal Price;
        public decimal? Stock;
        public string Barcode;
        /// <summary>
        /// What one unit of this product is: kg, g, litre, pack, or null/empty for a
        /// piece. A shop that sells meat and vegetables prices by the kilo, so the till
        /// has to know before it can ask for a weight instead of a count.
        /// </summary>
        public string Unit;
        public string SearchNorm;
        public string UpdatedAt;

        // Filled by the catalogue import (see Catalog/Import). Null means the shop has not
        // said, and blank never overwrites a value: an import that leaves a column empty
        // leaves the product as it was.
        public string Category;
        /// <summary>File name of the product's picture inside the shop's own images folder.</summary>
        public string Image;
        public string ImageUrl;
        public decimal? CompareAtPrice;
        public string Sku;
        public bool Available = true;
        // The pharmacy five: stored cashier-side until the server has columns for them.
        public string ScientificName;
        public string Form;
        public string Concentration;
        public string PackSize;
        public bool? Prescription;
    }
}
