using System;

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

        // 1264: the columns the widened pull carries. Each one is null/absent on a row that
        // came from a pull older than 1264, which is why none of them is required here.
        public string Category;
        /// <summary>piece, kg, g, litre or pack - null when the server has not sent one yet.</summary>
        public string Unit;
        public decimal? CompareAtPrice;
        public string ImageUrl;
        public string Sku;
        public bool Available = true;

        /// <summary>
        /// Declared medicine (products.is_medicine on the server, PR-1).
        /// False on a row from a pull older than PR-1; the name/category
        /// halves of MedicineGate.IsMedicineProduct still catch those.
        /// A medicine product is sellable only under an approved pharmacy
        /// licence stamp and never publishes to the customer apps.
        /// </summary>
        public bool IsMedicine;

        /// <summary>
        /// JSON of the fields a catalogue import wrote on this device that the
        /// platform has not been told about yet (ImportOverride), or null when
        /// the row is purely the server's. A pull re-applies these fields and
        /// never removes the row while this is set: imported goods must not
        /// vanish or revert silently on the first sync after a restart.
        /// </summary>
        public string ImportOverride;

        /// <summary>Units this build knows how to price and sell.</summary>
        public static readonly string[] KnownUnits = { "piece", "kg", "g", "litre", "pack" };

        /// <summary>
        /// True when this till understands the product's unit: either the server has not
        /// sent one (a pull from before 1264, which means a piece), or it is one of
        /// <see cref="KnownUnits"/>. A unit from a newer server that this build does not
        /// know is NOT guessed at: the price is per unit, so pricing an unknown unit as a
        /// piece is a wrong bill rather than a missing feature.
        /// </summary>
        public bool UnitRecognised
        {
            get
            {
                if (string.IsNullOrEmpty(Unit)) return true;
                return Array.IndexOf(KnownUnits, Unit) >= 0;
            }
        }

        /// <summary>A product this till may put on a sale line at all.</summary>
        public bool SellableAtThisTill { get { return Available && UnitRecognised; } }
    }
}
