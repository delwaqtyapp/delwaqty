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
        public string SearchNorm;
        public string UpdatedAt;

        /// <summary>products.base_unit_kind on the server: weight, piece, liter, carton or
        /// bundle (704). The price is the price of ONE of these, so the till has to know
        /// which one before it can ask the cashier for an amount: a weight product is
        /// rung in kilos, everything else by the piece. Null means the row predates the
        /// column, and null is treated as 'piece'.</summary>
        public string BaseUnitKind;
    }
}
