using System.Collections.Generic;

namespace Delwaqty.Pos.Core.Catalog.Import
{
    public enum CatalogImportState
    {
        New,
        Update,
        Rejected,
    }

    /// <summary>
    /// Why a row was rejected. The contract's own list is here - missing name_ar, price not
    /// a number, negative price, unknown unit, duplicate barcode inside the file, image
    /// named but not found, barcode belonging to a different shop - plus the cases a real
    /// file produces that the contract does not name (a fractional quantity on a counted
    /// product, a flag that is neither 1 nor 0, a row with more cells than the header).
    /// Naming them is the point: an unnamed rejection is a merchant staring at a row.
    /// </summary>
    public enum CatalogImportReason
    {
        None,
        TooManyFields,
        DuplicateBarcodeInFile,
        MissingNameAr,
        PriceRequired,
        PriceNotANumber,
        PriceNegative,
        UnknownUnit,
        StockNotANumber,
        StockNegative,
        StockFractionalForCount,
        CompareAtPriceNotANumber,
        CompareAtPriceNegative,
        AvailableNotAFlag,
        PrescriptionNotAFlag,
        BarcodeOtherShop,
        ImageNotFound,
    }

    /// <summary>
    /// One row of the file, after it was read and judged. A field that is null was blank in
    /// the file, and blank never means zero or empty: a blank price on an existing product
    /// leaves the price alone, and a blank name_en leaves the name_en alone. That rule lives
    /// here as null, and the applier is what keeps it.
    /// </summary>
    public sealed class CatalogImportRow
    {
        public int Line;
        public CatalogImportState State = CatalogImportState.New;
        public CatalogImportReason Reason = CatalogImportReason.None;
        /// <summary>The offending value, or the line a duplicate first appeared on.</summary>
        public string ReasonDetail;

        public string Barcode;
        public string NameAr;
        public string NameEn;
        public string Category;
        /// <summary>Lower-cased kg/g/litre/pack/piece, or null for a piece.</summary>
        public string Unit;
        public string Sku;
        public string Image;
        public string ImageUrl;
        public decimal? Price;
        public decimal? CompareAtPrice;
        public decimal? Stock;
        public bool Available = true;
        /// <summary>False when the file did not say, so an update leaves the flag alone.</summary>
        public bool AvailableGiven;

        // The pharmacy five ride the same runner and are stored cashier-side.
        public string ScientificName;
        public string Form;
        public string Concentration;
        public string PackSize;
        public bool? Prescription;

        /// <summary>The local product this row would update; null means the row is new.</summary>
        public RetailProduct Existing;

        /// <summary>The sentence a merchant reads beside this row.</summary>
        public string ReasonText
        {
            get { return CatalogImportMessages.Reason(Reason, ReasonDetail); }
        }
    }

    /// <summary>
    /// What the validator needs from the shop it is importing into: the catalogue it already
    /// has, the picture files sitting in the folder next to the CSV, and the barcodes the
    /// server says belong to somebody else.
    /// </summary>
    public sealed class CatalogImportContext
    {
        public List<RetailProduct> Existing = new List<RetailProduct>();
        public HashSet<string> ImageFileNames = new HashSet<string>(System.StringComparer.OrdinalIgnoreCase);
        public HashSet<string> BarcodesOtherShops = new HashSet<string>(System.StringComparer.Ordinal);
    }
}
