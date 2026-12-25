using System;
using System.Collections.Generic;
using Delwaqty.Pos.Core.Licensing;

namespace Delwaqty.Pos.Core.Import
{
    /// <summary>A file that cannot be read as a catalogue at all, as opposed to a row that is rejected.</summary>
    public sealed class CatalogImportFormatException : Exception
    {
        public CatalogImportFormatException(string message) : base(message) { }
    }

    /// <summary>What apply will do to one row of the file.</summary>
    public enum ImportRowState
    {
        /// <summary>No product in this shop matches the row. Apply creates it.</summary>
        New,
        /// <summary>A product matches and at least one filled field differs. Apply writes those fields.</summary>
        Update,
        /// <summary>A product matches and nothing the row fills in differs. Apply writes nothing.</summary>
        Unchanged,
        /// <summary>The row will not be written, and <see cref="ImportRow.Reason"/> says why.</summary>
        Rejected,
    }

    /// <summary>One field the row would change, old value to new value, as the preview shows it.</summary>
    public sealed class ImportFieldChange
    {
        public string Field;
        public string OldValue;
        public string NewValue;
    }

    /// <summary>One row of the file, read and judged. A blank cell is null here, never zero and never empty text.</summary>
    public sealed class ImportRow
    {
        /// <summary>1-based line in the file, so the preview can name the row the shop has to fix.</summary>
        public int Line;
        public ImportRowState State;

        /// <summary>Every reason this row is rejected, not only the first: fixing one at a time is a loop.</summary>
        public readonly List<string> Reasons = new List<string>();

        public string Reason { get { return string.Join("; ", Reasons); } }

        /// <summary>
        /// Things the shop should know about a row that is still written. A warning never stops a
        /// row: it is something that happened to the import, not something wrong with the file.
        /// </summary>
        public readonly List<string> Warnings = new List<string>();

        public string Warning { get { return string.Join("; ", Warnings); } }

        // Keys the row is matched on.
        public string ItemId;
        public string Barcode;
        public string Sku;

        // Values the row fills in. Null means the cell was blank.
        public string NameAr;
        public string NameEn;
        public string Category;
        public string Unit;
        public decimal? Price;
        public decimal? CompareAtPrice;
        public decimal? Stock;
        public bool? Available;

        /// <summary>The picture the row resolved: an https link, or the file name it found in the images folder.</summary>
        public string ImageRef;
        /// <summary>Where <see cref="ImageRef"/> came from: "link", "file", "barcode-file", "sku-file", or null.</summary>
        public string ImageSource;
        /// <summary>The raw `image` cell (a file name), null when blank.</summary>
        public string ImageCell;
        /// <summary>The raw `image_url` cell, null when blank.</summary>
        public string ImageUrlCell;
        /// <summary>Raw numeric cells, kept so a blank cell can be told from one filled with something that is not a number.</summary>
        public string PriceCell;
        public string CompareAtPriceCell;
        public string StockCell;
        public string AvailableCell;
        /// <summary>Pharmacy columns, by contract name.</summary>
        public readonly Dictionary<string, string> Extras = new Dictionary<string, string>();

        /// <summary>
        /// The gate counted this row as medicine (name, category, or
        /// pharmacy columns) and the shop's license proof was approved
        /// when the preview judged it: the row lands as declared
        /// medicine, never as a generic product. Apply re-reads the
        /// license before writing, so this flag is the row's intent,
        /// not a lasting permission.
        /// </summary>
        public bool IsMedicine;

        /// <summary>
        /// A new row whose stock cell was blank. Stock stays untracked (NULL) rather than
        /// becoming a claim of zero, and the preview counts these rows before apply.
        /// </summary>
        public bool StockUntracked;

        /// <summary>The product this row matched, for an update or an unchanged row.</summary>
        public string ProductId;

        /// <summary>
        /// The key the row matched on: "item_id", "barcode", "sku" or "name_ar". Apply re-reads
        /// by this key and no weaker one, because a row that falls back to a weaker key after a
        /// stronger one failed is a row that lands on a different product.
        /// </summary>
        public string MatchedBy;

        public readonly List<ImportFieldChange> Changes = new List<ImportFieldChange>();

        public bool IsWritten { get { return State == ImportRowState.New || State == ImportRowState.Update; } }

        /// <summary>
        /// The same row with no changes recorded, so apply can compare it against the catalogue
        /// as it stands without touching what the preview showed.
        /// </summary>
        public ImportRow Fresh()
        {
            var c = new ImportRow
            {
                Line = Line, State = State, MatchedBy = MatchedBy, ItemId = ItemId, Barcode = Barcode,
                Sku = Sku, NameAr = NameAr, NameEn = NameEn, Category = Category, Unit = Unit,
                Price = Price, CompareAtPrice = CompareAtPrice, Stock = Stock, Available = Available,
                ImageRef = ImageRef, ImageSource = ImageSource, ImageCell = ImageCell,
                ImageUrlCell = ImageUrlCell, PriceCell = PriceCell,
                CompareAtPriceCell = CompareAtPriceCell, StockCell = StockCell, AvailableCell = AvailableCell,
                StockUntracked = StockUntracked, ProductId = ProductId, IsMedicine = IsMedicine,
            };
            foreach (var kv in Extras) c.Extras[kv.Key] = kv.Value;
            return c;
        }
    }

    /// <summary>What the file would do, before anything is written.</summary>
    public sealed class ImportPreview
    {
        public readonly List<ImportRow> Rows = new List<ImportRow>();
        public int NewCount;
        public int UpdateCount;
        public int UnchangedCount;
        public int RejectedCount;
        /// <summary>New products that will be imported with stock untracked, because the file did not say.</summary>
        public int NewWithoutStock;
        /// <summary>Category names the file introduces that this shop does not already carry, by name.</summary>
        public readonly List<string> NewCategories = new List<string>();

        /// <summary>
        /// Header names this importer does not read that hold a value somewhere in the file, so the
        /// preview can name what the shop is about to lose instead of reporting a clean import.
        /// A column with no name at all is named here as well, because its data has nowhere to go.
        /// Empty when every column in the file was read.
        /// </summary>
        public readonly List<string> UnknownColumns = new List<string>();

        /// <summary>
        /// Header names that appear more than once where a later copy holds a value. Only the first
        /// copy is read, so the later values are not imported; they are named here for the same
        /// reason as <see cref="UnknownColumns"/>. Empty when no column is repeated.
        /// </summary>
        public readonly List<string> DuplicateColumns = new List<string>();

        /// <summary>
        /// The pharmacy columns this file fills, by name, when the catalogue cannot hold them. Empty
        /// when the file carries none, or when the catalogue can hold them.
        /// </summary>
        public readonly List<string> PharmacyColumns = new List<string>();

        /// <summary>
        /// True when this preview ran under an approved pharmacy license
        /// proof: medicine rows were judged as declared medicine, not
        /// refused. Apply does not trust this flag as permission — it
        /// re-reads the license at write time — it records what the
        /// preview promised the shop.
        /// </summary>
        public bool MedicineAllowed;

        /// <summary>
        /// True when the catalogue this preview ran against could hold
        /// the pharmacy columns. Apply compares it with the sink that
        /// will actually take the rows: a capability downgrade between
        /// preview and apply still refuses the rows whose columns would
        /// be dropped, while the production door — the same non-holding
        /// sink at preview and apply — lands a licensed pharmacy's rows
        /// with the columns named in a warning.
        /// </summary>
        public bool PharmacyColumnsHeld;

        /// <summary>Rows that are written but carry something the shop should see first.</summary>
        public int WarningCount;
        /// <summary>New products that land without a picture because no images folder was supplied.</summary>
        public int NewWithoutPicture;

        /// <summary>
        /// New products that will have no picture at all: the row named none, or it named one and no
        /// folder was supplied. The screen shows this rather than <see cref="NewWithoutPicture"/>,
        /// because a warning total mixes a missing picture with everything else a row can warn about.
        /// </summary>
        public int NewWithNoPicture;

        /// <summary>
        /// True when the file declares columns that will not be imported: an unknown or unnamed
        /// column holding values, or a repeated column whose later copy holds values.
        /// </summary>
        public bool HasUnimportedColumns
        {
            get { return UnknownColumns.Count > 0 || DuplicateColumns.Count > 0; }
        }

        public List<ImportRow> WarningRows
        {
            get
            {
                var list = new List<ImportRow>();
                foreach (var r in Rows) if (r.Warnings.Count > 0) list.Add(r);
                return list;
            }
        }

        public List<ImportRow> RejectedRows
        {
            get
            {
                var list = new List<ImportRow>();
                foreach (var r in Rows) if (r.State == ImportRowState.Rejected) list.Add(r);
                return list;
            }
        }
    }

    /// <summary>What the shop's catalogue holds today, as the importer sees it.</summary>
    public sealed class CatalogProductRecord
    {
        public string Id;
        public string Name;
        public string NameAr;
        public string Category;
        public string Unit;
        public string Barcode;
        public string Sku;
        public string ImageUrl;
        public decimal Price;
        public decimal? CompareAtPrice;
        public decimal? Stock;
        public bool Available = true;
        /// <summary>The server's medicine flag (products.is_medicine), as this catalogue holds it.</summary>
        public bool IsMedicine;
        public Dictionary<string, string> Extras;
    }

    public sealed class ImportOptions
    {
        /// <summary>
        /// File names present in the images folder. Null means the caller supplied no folder,
        /// so a named picture is recorded but its absence is not checked - an import run with
        /// no folder must not reject every row that names one.
        /// </summary>
        public IList<string> ImageFiles;

        /// <summary>
        /// The shop's pharmacy-license verdict, asked when the preview
        /// judges the file. Medicine rows follow it exactly as AddLine
        /// does: refused at the door under any state but a currently
        /// approved proof, landed as declared medicine under one. Null,
        /// a provider that returns null, or one that throws means no
        /// approved proof — medicine refused, grocery untouched. The
        /// verdict is the pull's pharmacy_license state; the import
        /// never recomputes approval from status and expiry.
        /// </summary>
        public Func<PharmacyLicenseState> PharmacyLicenseProvider;

        /// <summary>Injectable clock for the license window; null means the real UTC clock.</summary>
        public Func<DateTimeOffset> Clock;

    }

    /// <summary>Where an applied import writes. The local catalogue sink lands with the model extension.</summary>
    /// <summary>
    /// How one row of the file ended. These are the contract's words and the only ones a result
    /// may use: see pos/docs/catalog-import-apply-contract.md.
    /// </summary>
    public enum ImportOutcome
    {
        /// <summary>The preview said new, and no product matches the row now.</summary>
        Created,
        /// <summary>The preview said new, but a product matches the row now. Nothing is created.</summary>
        Adopted,
        /// <summary>The preview said update, the product is there, and the row's fields differ from it.</summary>
        Updated,
        /// <summary>As updated, and a field had moved since the preview. The row still wins.</summary>
        UpdatedOverChange,
        /// <summary>The product is there and nothing the row fills in differs from it now.</summary>
        Unchanged,
        /// <summary>The preview said update and the product is gone. Nothing is created in its place.</summary>
        SkippedDeleted,
        /// <summary>The row failed validation in the preview.</summary>
        SkippedRejected,
        /// <summary>The file had a rejected row and the shop did not accept a partial import.</summary>
        SkippedNotAccepted,
    }

    /// <summary>What happened to one row of the file, in the contract's words.</summary>
    public sealed class ImportRowOutcome
    {
        public int Line;
        public ImportOutcome Outcome;
        public string ProductId;
        /// <summary>For updated_over_change: each field that moved, what the preview showed, what it is now.</summary>
        public readonly List<ImportFieldChange> Moved = new List<ImportFieldChange>();
        /// <summary>Why the row was not written, or anything else the shop should know about it.</summary>
        public string Reason;
    }

    /// <summary>
    /// Where an applied import writes. Apply re-reads the shop through this sink, writes through
    /// it, and the sink owns the one transaction: either every row apply decided to write lands,
    /// or none does.
    /// </summary>
    public interface ICatalogImportSink
    {
        /// <summary>
        /// Whether this catalogue can hold the five pharmacy columns (scientific_name, form,
        /// concentration, pack_size, prescription). One place, read by the preview and read again
        /// by apply: a catalogue that cannot hold them refuses the file rather than dropping them,
        /// and a preview cannot promise what the sink will not keep.
        /// </summary>
        bool SupportsPharmacyColumns { get; }

        /// <summary>
        /// Whether this catalogue can store a picture that came from the import's images folder.
        /// The till's own catalogue holds a picture link, not a file, so a file picture is refused
        /// until the copy exists.
        /// </summary>
        bool SupportsPictureFiles { get; }

        /// <summary>The shop's catalogue as it stands, read at the moment apply writes.</summary>
        IList<CatalogProductRecord> ReadAll();
        /// <summary>Open the write. Everything apply writes until Commit lands in one transaction.</summary>
        void Begin();
        /// <summary>Create the product and return its id.</summary>
        string Create(ImportRow row);
        void Update(string productId, ImportRow row);
        void Commit();
        /// <summary>Undo everything written since Begin. Called when a write throws.</summary>
        void Rollback();
    }

    public sealed class ImportResult
    {
        /// <summary>False when the run wrote nothing because the file had rejected rows and partial import was not accepted.</summary>
        public bool Applied;
        public int Created;
        public int Adopted;
        public int Updated;
        /// <summary>Updated, and a field had moved in the catalogue since the preview.</summary>
        public int UpdatedOverChange;
        public int Unchanged;
        /// <summary>Rows the preview said were updates, whose product is no longer there.</summary>
        public int SkippedDeleted;
        /// <summary>Rows not written because the file had a rejected row and a partial import was not accepted.</summary>
        public int SkippedNotAccepted;
        /// <summary>Every row, in the contract's words, in file order.</summary>
        public readonly List<ImportRowOutcome> Outcomes = new List<ImportRowOutcome>();
        /// <summary>Rows not written, with the line and the reason, so the shop is told what was skipped and why.</summary>
        public int Skipped;
        public readonly List<string> SkippedReasons = new List<string>();
    }
}
