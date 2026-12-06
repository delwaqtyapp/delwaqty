namespace Delwaqty.Pos.Core.Catalog
{
    /// <summary>
    /// One row of a retail merchant's own products table, cached locally for
    /// offline lookup. Mirrors the `products` array of cashier_sync_pull.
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
    }
}
