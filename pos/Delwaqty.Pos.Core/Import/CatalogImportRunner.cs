using System;
using System.Collections.Generic;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Core.Import
{
    /// <summary>
    /// The catalogue import runner: parse, validate, preview, apply - four separated steps.
    ///
    /// Preview reads the whole file, matches every row against the shop's own catalogue,
    /// and returns what each row would do, including the line number and the reason for
    /// every row that will not be written. Apply writes only what the preview named, and
    /// writes nothing at all when the file has a rejected row unless the caller says the
    /// shop accepted a partial import.
    ///
    /// Two rules the rest of this file exists to keep:
    /// - A blank cell is not a value. It never becomes zero, never becomes empty text, and
    ///   on an update row it means "leave this as it is". The one place a blank cell decides
    ///   something is a new product's stock, and there it leaves stock untracked (NULL)
    ///   rather than claiming zero - see <see cref="ImportRow.StockUntracked"/>.
    /// - A rejected row never stops the good ones. The shop fixes the file and re-imports;
    ///   the second import updates what the first created, because a row is matched by the
    ///   same keys both times.
    /// </summary>
    public static class CatalogImportRunner
    {
        /// <summary>Units the contract accepts. A blank unit is a piece on a new row and "leave it" on an update row.</summary>
        public static readonly string[] Units = { "piece", "kg", "g", "litre", "pack" };
        /// <summary>Picture formats the import accepts.</summary>
        public static readonly string[] ImageExtensions = { ".jpg", ".jpeg", ".png", ".webp" };
        /// <summary>Units that are counted, so their stock is whole.</summary>
        private static readonly string[] WholeUnits = { "piece", "pack" };
        private static readonly string[] PharmacyColumns =
            { "scientific_name", "form", "concentration", "pack_size", "prescription" };

        /// <summary>
        /// The columns this importer reads. A header that is not one of these is a column whose
        /// values never reach a product, so the preview names it rather than letting the file
        /// import "clean" with a column of the shop's data gone. The pharmacy columns are read
        /// into the row's extras, so they are known here even when the catalogue cannot keep them.
        /// </summary>
        private static readonly string[] KnownColumns =
        {
            "item_id", "barcode", "sku", "name_ar", "name_en", "category", "unit", "image",
            "image_url", "price", "compare_at_price", "stock", "available",
        };

        /// <summary>The columns that state a size. Two rows with one name and two sizes are two products.</summary>
        private static readonly string[] SizeColumns = { "form", "concentration", "pack_size" };

        public const string DefaultUnit = "piece";

        /// <summary>Read the file and say what applying it would do. Writes nothing.</summary>
        public static ImportPreview Preview(string csvText, IList<CatalogProductRecord> existing, ImportOptions options)
        {
            // A caller holding a list rather than a sink is describing a catalogue that cannot hold
            // the pharmacy columns and cannot store a picture file - the cashier's catalogue today.
            return PreviewCore(csvText, existing, options, false, true);
        }

        /// <summary>
        /// The preview the door runs: the shop comes from the sink and so does what the sink can
        /// hold, so the two surfaces cannot disagree about what will be kept.
        /// </summary>
        public static ImportPreview PreviewWithSink(string csvText, ICatalogImportSink sink, ImportOptions options)
        {
            if (sink == null) throw new ArgumentNullException("sink");
            return PreviewCore(csvText, sink.ReadAll(), options, sink.SupportsPharmacyColumns, sink.SupportsPictureFiles);
        }

        private static ImportPreview PreviewCore(string csvText, IList<CatalogProductRecord> existing,
            ImportOptions options, bool pharmacySupported, bool pictureFilesSupported)
        {
            var products = existing ?? new List<CatalogProductRecord>();
            var opts = options ?? new ImportOptions();
            var records = CsvReader.Parse(csvText);
            if (records.Count == 0) throw new CatalogImportFormatException("الملف فاضي");

            var header = records[0];
            var col = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            // Columns the header declares and this importer does not read. Kept with their index
            // so the preview can name only the ones that actually hold a value: an empty spare
            // column is not something the shop has to fix.
            var unread = new List<KeyValuePair<string, int>>();
            var repeated = new List<KeyValuePair<string, int>>();
            for (int i = 0; i < header.Cells.Length; i++)
            {
                var name = (header.Cells[i] ?? "").Trim();
                if (name.Length == 0)
                {
                    // A column with no name is still a column: anything typed under it is data
                    // with nowhere to go, and a pasted sheet leaves one behind more often than
                    // anyone expects.
                    unread.Add(new KeyValuePair<string, int>("(بدون اسم)", i));
                    continue;
                }
                if (col.ContainsKey(name))
                {
                    // The first copy is the one read. A second copy's values are not imported,
                    // and until now the file looked clean while they vanished.
                    repeated.Add(new KeyValuePair<string, int>(name, i));
                    continue;
                }
                if (!IsKnownColumn(name))
                {
                    unread.Add(new KeyValuePair<string, int>(name, i));
                    continue;
                }
                col[name] = i;
            }
            var missing = new List<string>();
            if (!col.ContainsKey("name_ar")) missing.Add("name_ar");
            if (!col.ContainsKey("price")) missing.Add("price");
            if (missing.Count > 0)
                throw new CatalogImportFormatException("الملف مفيهوش عمود " + string.Join(" أو ", missing));

            var byId = new Dictionary<string, CatalogProductRecord>(StringComparer.Ordinal);
            var byBarcode = new Dictionary<string, List<CatalogProductRecord>>(StringComparer.Ordinal);
            var bySku = new Dictionary<string, List<CatalogProductRecord>>(StringComparer.OrdinalIgnoreCase);
            var byName = new Dictionary<string, List<CatalogProductRecord>>(StringComparer.Ordinal);
            var categories = new HashSet<string>(StringComparer.Ordinal);
            foreach (var p in products)
            {
                if (p == null) continue;
                if (!string.IsNullOrEmpty(p.Id) && !byId.ContainsKey(p.Id)) byId[p.Id] = p;
                Add(byBarcode, CanonicalBarcode(p.Barcode), p);
                Add(bySku, p.Sku, p);
                Add(byName, ArabicNormalizer.Normalize(p.NameAr), p);
                var c = ArabicNormalizer.Normalize(p.Category);
                if (c != null) categories.Add(c);
            }

            var preview = new ImportPreview();
            foreach (var c in unread)
                if (ColumnHasValues(records, c.Value) && !preview.UnknownColumns.Contains(c.Key))
                    preview.UnknownColumns.Add(c.Key);
            foreach (var c in repeated)
                if (ColumnHasValues(records, c.Value) && !preview.DuplicateColumns.Contains(c.Key))
                    preview.DuplicateColumns.Add(c.Key);
            var barcodeLines = new Dictionary<string, List<int>>(StringComparer.Ordinal);
            var skuLines = new Dictionary<string, List<int>>(StringComparer.OrdinalIgnoreCase);
            for (int r = 1; r < records.Count; r++)
            {
                var row = ReadRow(records[r], col);
                preview.Rows.Add(row);
                if (row.Barcode != null)
                {
                    List<int> lines;
                    if (!barcodeLines.TryGetValue(row.Barcode, out lines))
                    {
                        lines = new List<int>();
                        barcodeLines[row.Barcode] = lines;
                    }
                    lines.Add(row.Line);
                }
                if (row.Sku != null)
                {
                    List<int> lines;
                    if (!skuLines.TryGetValue(row.Sku, out lines))
                    {
                        lines = new List<int>();
                        skuLines[row.Sku] = lines;
                    }
                    lines.Add(row.Line);
                }
            }

            preview.PharmacyColumnsHeld = pharmacySupported;
            PharmacyLicenseState previewLicense;
            DateTimeOffset previewNow;
            preview.MedicineAllowed = LicensedNow(opts, out previewLicense, out previewNow);
            var licenseRefusal = PharmacyLicenseRefusal.For(previewLicense, previewNow);
            var licenseRefusalText = licenseRefusal != null
                ? licenseRefusal.Message : MedicineGate.RefusalText;

            var seenCategories = new HashSet<string>(categories, StringComparer.Ordinal);
            var sameProductTwice = SameProductTwice(preview.Rows);
            foreach (var row in preview.Rows)
            {
                List<int> alsoOn;
                if (sameProductTwice.TryGetValue(row.Line, out alsoOn)) Reject(row, SameProductReason(alsoOn));
                Judge(row, byId, byBarcode, bySku, byName, barcodeLines, skuLines, opts, pharmacySupported,
                    preview.MedicineAllowed, licenseRefusalText);
                if (!pictureFilesSupported && row.ImageSource == "file")
                    row.Warnings.Add(PictureFileNotCopied(row.ImageRef));
            }
            RefuseRowsToldApartOnlyByDiscardedSizes(preview, pharmacySupported);
            foreach (var row in preview.Rows)
            {
                if (row.Warnings.Count > 0)
                {
                    preview.WarningCount++;
                    if (row.State == ImportRowState.New) preview.NewWithoutPicture++;
                }
                if (row.State == ImportRowState.New && row.ImageRef == null) preview.NewWithNoPicture++;
                if (!pharmacySupported)
                {
                    foreach (var kv in row.Extras)
                        if (!preview.PharmacyColumns.Contains(kv.Key)) preview.PharmacyColumns.Add(kv.Key);
                }
                switch (row.State)
                {
                    case ImportRowState.New:
                        preview.NewCount++;
                        if (row.StockUntracked) preview.NewWithoutStock++;
                        var cat = ArabicNormalizer.Normalize(row.Category);
                        if (cat != null && seenCategories.Add(cat)) preview.NewCategories.Add(row.Category);
                        break;
                    case ImportRowState.Update: preview.UpdateCount++; break;
                    case ImportRowState.Unchanged: preview.UnchangedCount++; break;
                    default: preview.RejectedCount++; break;
                }
            }
            return preview;
        }

        /// <summary>
        /// Write what the preview named. With a rejected row in the file nothing is written
        /// unless <paramref name="acceptPartial"/> is true, and then the result says how many
        /// rows were skipped and why.
        /// </summary>
        public static ImportResult Apply(ImportPreview preview, ICatalogImportSink sink, bool acceptPartial)
        {
            return Apply(preview, sink, acceptPartial, null, DateTimeOffset.UtcNow);
        }

        /// <summary>
        /// Apply with the license verdict as it stands at write time. A
        /// preview judged under an approved proof is not a lasting
        /// permission: medicine rows are re-judged against
        /// <paramref name="licenseNow"/> before anything is written, so
        /// a proof revoked or expired while the preview sat open refuses
        /// the file instead of landing medicine on a stale approval.
        /// </summary>
        public static ImportResult Apply(ImportPreview preview, ICatalogImportSink sink, bool acceptPartial,
            PharmacyLicenseState licenseNow, DateTimeOffset nowUtc)
        {
            if (preview == null) throw new ArgumentNullException("preview");
            if (sink == null) throw new ArgumentNullException("sink");

            var result = new ImportResult();
            if (preview.RejectedCount > 0 && !acceptPartial)
            {
                result.Applied = false;
                result.Unchanged = preview.UnchangedCount;
                foreach (var row in preview.Rows)
                {
                    if (row.State == ImportRowState.Rejected)
                    {
                        result.Skipped++;
                        result.SkippedReasons.Add("السطر " + row.Line + ": " + row.Reason);
                        result.Outcomes.Add(Outcome(row, ImportOutcome.SkippedRejected, row.Reason));
                    }
                    else if (row.State == ImportRowState.New || row.State == ImportRowState.Update)
                    {
                        result.SkippedNotAccepted++;
                        result.Outcomes.Add(Outcome(row, ImportOutcome.SkippedNotAccepted,
                            "the file has a rejected row and a partial import was not accepted"));
                    }
                    else result.Outcomes.Add(Outcome(row, ImportOutcome.Unchanged, null));
                }
                return result;
            }

            // The sink has the last word on what it can keep. A preview built against a catalogue
            // that could hold these columns is not permission for a sink that cannot: refuse the
            // file rather than write rows with their data dropped on the floor.
            var cannotKeep = CannotKeep(preview, sink, licenseNow, nowUtc);
            if (cannotKeep.Count > 0)
            {
                result.Applied = false;
                result.Unchanged = preview.UnchangedCount;
                foreach (var row in preview.Rows)
                {
                    string why;
                    if (cannotKeep.TryGetValue(row, out why))
                    {
                        result.Skipped++;
                        result.SkippedReasons.Add("السطر " + row.Line + ": " + why);
                        result.Outcomes.Add(Outcome(row, ImportOutcome.SkippedRejected, why));
                    }
                    else if (row.State == ImportRowState.Rejected)
                    {
                        result.Skipped++;
                        result.SkippedReasons.Add("السطر " + row.Line + ": " + row.Reason);
                        result.Outcomes.Add(Outcome(row, ImportOutcome.SkippedRejected, row.Reason));
                    }
                    else if (row.State == ImportRowState.New || row.State == ImportRowState.Update)
                    {
                        result.SkippedNotAccepted++;
                        result.Outcomes.Add(Outcome(row, ImportOutcome.SkippedNotAccepted,
                            "the file carries data this catalogue cannot keep and nothing was written"));
                    }
                    else result.Outcomes.Add(Outcome(row, ImportOutcome.Unchanged, null));
                }
                return result;
            }

            // The preview is a snapshot; the catalogue is the truth. Read it now, by the key each
            // row matched on, and never a weaker one.
            var shop = new ShopIndex(sink.ReadAll());
            sink.Begin();
            try
            {
                foreach (var row in preview.Rows) ApplyRow(row, shop, sink, result);
                sink.Commit();
                result.Applied = true;
            }
            catch
            {
                sink.Rollback();
                throw;
            }
            return result;
        }

        /// <summary>
        /// The rows this write must not make, each with the reason the
        /// shop is given. Two rules, both read at write time:
        /// the license proof as it stands now (a preview's approval is
        /// not a lasting permission — a proof revoked or expired while
        /// the preview sat open refuses its medicine rows here), and
        /// the sink's column capability against what the preview was
        /// promised (a preview built against a catalogue that holds the
        /// pharmacy columns is not permission for a sink that cannot
        /// to drop them). The production door previews and applies
        /// against the same non-holding sink, so a licensed pharmacy's
        /// rows land there with the columns named in a warning.
        /// </summary>
        private static Dictionary<ImportRow, string> CannotKeep(ImportPreview preview,
            ICatalogImportSink sink, PharmacyLicenseState licenseNow, DateTimeOffset nowUtc)
        {
            var cannot = new Dictionary<ImportRow, string>();
            var licensed = licenseNow != null && licenseNow.IsLicensed(nowUtc);
            var refusal = PharmacyLicenseRefusal.For(licenseNow, nowUtc);
            var refusalText = refusal != null ? refusal.Message : MedicineGate.RefusalText;
            foreach (var row in preview.Rows)
            {
                if (row.State == ImportRowState.Rejected || row.State == ImportRowState.Unchanged) continue;
                if (IsMedicineRow(row) && !licensed)
                {
                    cannot[row] = MedicineRefusal(row, refusalText, sink.SupportsPharmacyColumns);
                    continue;
                }
                if (row.Extras.Count > 0 && !sink.SupportsPharmacyColumns && preview.PharmacyColumnsHeld)
                    cannot[row] = PharmacyNotSupported(row.Extras);
            }
            return cannot;
        }

        private static void ApplyRow(ImportRow row, ShopIndex shop, ICatalogImportSink sink, ImportResult result)
        {
            if (row.State == ImportRowState.Rejected)
            {
                result.Skipped++;
                result.SkippedReasons.Add("السطر " + row.Line + ": " + row.Reason);
                result.Outcomes.Add(Outcome(row, ImportOutcome.SkippedRejected, row.Reason));
                return;
            }

            var now = row.State == ImportRowState.New ? shop.FindByKeys(row) : shop.FindByKey(row.MatchedBy, row);

            if (row.State == ImportRowState.New)
            {
                if (now == null)
                {
                    var id = sink.Create(row);
                    shop.Add(row, id);
                    result.Created++;
                    result.Outcomes.Add(Outcome(row, ImportOutcome.Created, null, id));
                    return;
                }
                // A product matches the row now, though the preview said it was new: nothing is
                // created, the row's filled fields go onto that product, and the result says
                // adopted rather than created so the shop is not told the product exists twice.
                var fresh = row.Fresh();
                Compare(fresh, now);
                if (fresh.Changes.Count > 0)
                {
                    var claimedAdopted = SkuClaimedSincePreview(sink, row, now.Id);
                    if (claimedAdopted != null)
                    {
                        result.Skipped++;
                        result.SkippedReasons.Add("السطر " + row.Line + ": " + claimedAdopted);
                        result.Outcomes.Add(Outcome(row, ImportOutcome.SkippedRejected, claimedAdopted, now.Id));
                        return;
                    }
                    sink.Update(now.Id, row);
                }
                result.Adopted++;
                result.Outcomes.Add(Outcome(row, ImportOutcome.Adopted, null, now.Id));
                return;
            }

            if (now == null)
            {
                // The merchant asked to change a product, not to recreate one, and a recreated
                // product loses the id the export depends on.
                var why = row.State == ImportRowState.Unchanged
                    ? "الصنف اللي السطر ده عنه مش موجود في الكاشير دلوقتي"
                    : "الصنف اللي السطر ده بيعدّله مش موجود في الكاشير دلوقتي";
                result.Skipped++;
                result.SkippedDeleted++;
                result.SkippedReasons.Add("السطر " + row.Line + ": " + why);
                result.Outcomes.Add(Outcome(row, ImportOutcome.SkippedDeleted, why));
                return;
            }

            var again = row.Fresh();
            Compare(again, now);
            if (again.Changes.Count == 0)
            {
                result.Unchanged++;
                result.Outcomes.Add(Outcome(row, ImportOutcome.Unchanged, null, now.Id));
                return;
            }

            if (row.State == ImportRowState.Unchanged)
            {
                // The preview told the shop this row would change nothing, and the catalogue has
                // moved since. Writing would undo an edit the shop never saw, so nothing is
                // written and the row says so.
                result.Unchanged++;
                result.Outcomes.Add(Outcome(row, ImportOutcome.Unchanged,
                    "the catalogue changed since the preview, when this row changed nothing; nothing was written", now.Id));
                return;
            }

            var claimed = SkuClaimedSincePreview(sink, row, now.Id);
            if (claimed != null)
            {
                result.Skipped++;
                result.SkippedReasons.Add("السطر " + row.Line + ": " + claimed);
                result.Outcomes.Add(Outcome(row, ImportOutcome.SkippedRejected, claimed, now.Id));
                return;
            }

            sink.Update(now.Id, row);
            var moved = MovedFields(row, again);
            if (moved.Count > 0)
            {
                result.UpdatedOverChange++;
                result.Outcomes.Add(Outcome(row, ImportOutcome.UpdatedOverChange, null, now.Id, moved));
            }
            else
            {
                result.Updated++;
                result.Outcomes.Add(Outcome(row, ImportOutcome.Updated, null, now.Id));
            }
        }

        /// <summary>
        /// The fields whose value in the catalogue is not what the preview showed. The row still
        /// wins - it is the merchant's instruction - and this is what makes the change in between
        /// visible instead of silently overwritten.
        /// </summary>
        private static List<ImportFieldChange> MovedFields(ImportRow row, ImportRow fresh)
        {
            var moved = new List<ImportFieldChange>();
            foreach (var change in fresh.Changes)
            {
                string previewOld = null;
                foreach (var was in row.Changes) if (was.Field == change.Field) { previewOld = was.OldValue; break; }
                if (string.Equals(previewOld, change.OldValue, StringComparison.Ordinal)) continue;
                moved.Add(new ImportFieldChange { Field = change.Field, OldValue = previewOld, NewValue = change.OldValue });
            }
            return moved;
        }

        /// <summary>
        /// The SKU this row is about to write, checked against the catalogue as it stands NOW.
        ///
        /// Apply reads the catalogue once, before Begin, and decides every row against that
        /// snapshot. Anything that claims a SKU between that read and this row's write is
        /// invisible to it - a validation done before a write is a claim about a moment that has
        /// already passed - and the write then lands on a product that no longer owns the SKU,
        /// replacing that product's name with no error and no warning. The shop sells under a name
        /// it never chose, and nothing on any screen says why.
        ///
        /// So the owner of the SKU is read again immediately before the write. The write proceeds
        /// when the SKU is unclaimed, or when it is already this product's - the second case covers
        /// a stored SKU that differs from the file only by case, which is the same product spelled
        /// twice. Otherwise the row is skipped, and the sentence names the SKU and the product that
        /// holds it now: a refusal the shop can act on is worth more than a write it cannot see.
        /// </summary>
        private static string SkuClaimedSincePreview(ICatalogImportSink sink, ImportRow row, string productId)
        {
            if (row.Sku == null) return null;
            var holders = new List<CatalogProductRecord>();
            var fresh = sink.ReadAll();
            if (fresh != null)
            {
                foreach (var p in fresh)
                {
                    if (p == null || p.Sku == null) continue;
                    if (!string.Equals(p.Sku, row.Sku, StringComparison.OrdinalIgnoreCase)) continue;
                    holders.Add(p);
                }
            }
            if (holders.Count == 0) return null;
            if (holders.Count == 1 && holders[0].Id == productId) return null;

            var names = new List<string>();
            foreach (var p in holders) names.Add(Named(p));
            if (holders.Count > 1)
                return "الـ sku " + row.Sku + " بقى مستخدم في أكتر من صنف في المتجر دلوقتي: "
                       + string.Join("، ", names) + ". السطر ده ما اتكتبش";
            return "الـ sku " + row.Sku + " اتحجز لصنف تاني بعد ما الكاشير قرأ الأصناف: "
                   + names[0] + ". السطر ده ما اتكتبش، واسم الصنف التاني زي ما هو";
        }

        /// <summary>
        /// A product as a refusal names it: the name the shop reads, the SKU exactly as the
        /// catalogue spells it (so "abc" against a file's "ABC" is visible), and the id.
        /// </summary>
        private static string Named(CatalogProductRecord p)
        {
            var name = p.NameAr ?? p.Name ?? "(بلا اسم)";
            return name + " [sku " + p.Sku + "، " + (p.Id ?? "بلا رقم") + "]";
        }

        /// <summary>The same, for a refusal that has to name every product that collides.</summary>
        private static string NamedList(IEnumerable<CatalogProductRecord> products)
        {
            var names = new List<string>();
            foreach (var p in products) names.Add(Named(p));
            return string.Join("، ", names);
        }

        private static ImportRowOutcome Outcome(ImportRow row, ImportOutcome outcome, string reason,
            string productId = null, List<ImportFieldChange> moved = null)
        {
            var o = new ImportRowOutcome { Line = row.Line, Outcome = outcome, ProductId = productId, Reason = reason };
            if (moved != null) o.Moved.AddRange(moved);
            return o;
        }

        /// <summary>The shop's catalogue, indexed by every key a row can match on.</summary>
        private sealed class ShopIndex
        {
            private readonly Dictionary<string, CatalogProductRecord> _byId =
                new Dictionary<string, CatalogProductRecord>(StringComparer.Ordinal);
            private readonly Dictionary<string, List<CatalogProductRecord>> _byBarcode =
                new Dictionary<string, List<CatalogProductRecord>>(StringComparer.Ordinal);
            private readonly Dictionary<string, List<CatalogProductRecord>> _bySku =
                new Dictionary<string, List<CatalogProductRecord>>(StringComparer.OrdinalIgnoreCase);
            private readonly Dictionary<string, List<CatalogProductRecord>> _byName =
                new Dictionary<string, List<CatalogProductRecord>>(StringComparer.Ordinal);

            public ShopIndex(IList<CatalogProductRecord> products)
            {
                if (products == null) return;
                foreach (var p in products)
                {
                    if (p == null) continue;
                    if (!string.IsNullOrEmpty(p.Id) && !_byId.ContainsKey(p.Id)) _byId[p.Id] = p;
                    Add(_byBarcode, CanonicalBarcode(p.Barcode), p);
                    Add(_bySku, p.Sku, p);
                    Add(_byName, ArabicNormalizer.Normalize(p.NameAr), p);
                }
            }

            private static void Add(Dictionary<string, List<CatalogProductRecord>> map, string key, CatalogProductRecord p)
            {
                if (string.IsNullOrEmpty(key)) return;
                List<CatalogProductRecord> list;
                if (!map.TryGetValue(key, out list)) { list = new List<CatalogProductRecord>(); map[key] = list; }
                list.Add(p);
            }

            /// <summary>The product a row names, by the key the preview matched it on and no other.</summary>
            public CatalogProductRecord FindByKey(string key, ImportRow row)
            {
                if (key == "item_id")
                {
                    CatalogProductRecord p;
                    return row.ItemId != null && _byId.TryGetValue(row.ItemId, out p) ? p : null;
                }
                if (key == "barcode") return One(_byBarcode, row.Barcode);
                if (key == "sku") return One(_bySku, row.Sku);
                if (key == "name_ar")
                {
                    List<CatalogProductRecord> list;
                    if (row.NameAr == null || !_byName.TryGetValue(ArabicNormalizer.Normalize(row.NameAr), out list)) return null;
                    if (list.Count == 1) return list[0];
                    return NarrowByName(list, row);
                }
                return null;
            }

            /// <summary>What a row the preview called new names now, strongest key first.</summary>
            public CatalogProductRecord FindByKeys(ImportRow row)
            {
                if (row.ItemId != null) return FindByKey("item_id", row);
                if (row.Barcode != null) { var p = FindByKey("barcode", row); if (p != null) return p; }
                if (row.Sku != null) { var p = FindByKey("sku", row); if (p != null) return p; }
                return FindByKey("name_ar", row);
            }

            private static CatalogProductRecord One(Dictionary<string, List<CatalogProductRecord>> map, string key)
            {
                if (string.IsNullOrEmpty(key)) return null;
                List<CatalogProductRecord> list;
                return map.TryGetValue(key, out list) && list.Count == 1 ? list[0] : null;
            }

            /// <summary>A product apply just created, so a later row in the same file sees it.</summary>
            public void Add(ImportRow row, string id)
            {
                var p = new CatalogProductRecord
                {
                    Id = id, Name = row.NameEn, NameAr = row.NameAr, Category = row.Category,
                    Unit = row.Unit ?? DefaultUnit, Barcode = row.Barcode, Sku = row.Sku,
                    ImageUrl = row.ImageRef, Price = row.Price ?? 0m, CompareAtPrice = row.CompareAtPrice,
                    Stock = row.StockUntracked ? (decimal?)null : row.Stock, Available = row.Available ?? true,
                    IsMedicine = row.IsMedicine,
                };
                if (row.Extras.Count > 0)
                {
                    p.Extras = new Dictionary<string, string>();
                    foreach (var kv in row.Extras) p.Extras[kv.Key] = kv.Value;
                }
                if (!string.IsNullOrEmpty(id) && !_byId.ContainsKey(id)) _byId[id] = p;
                Add(_byBarcode, CanonicalBarcode(p.Barcode), p);
                Add(_bySku, p.Sku, p);
                // Not by name. A product created moments ago in this same apply is not something a
                // later row should adopt: a row that shares only the name is either the same
                // product written twice (the preview refuses that pair) or a second product the
                // unit tells apart, and adopting it would merge the two into one.
            }
        }

        /// <summary>
        /// The rows that are the same product written twice: the same name, and nothing in the
        /// row that tells the two apart. Both rows would land as a new product of the same name,
        /// or both would write over the same existing product, and the shop would find its stock
        /// counted twice or one row silently winning. The file is refused on those rows instead
        /// of the import guessing which one the shop meant. Returns every offending line, mapped
        /// to the other lines it collides with.
        ///
        /// A barcode or a sku the two rows disagree on does tell them apart, and so does an
        /// explicit unit that differs or a size in the pharmacy columns (form, concentration,
        /// pack_size): a kilo of rice and a bag of rice share a name and are two products, and
        /// refusing that file would teach the shop to stop importing its real catalogue. A key
        /// only one of the two rows carries is not a difference - the other row still has nothing
        /// to be told apart by.
        /// </summary>
        private static Dictionary<int, List<int>> SameProductTwice(IList<ImportRow> rows)
        {
            var found = new Dictionary<int, List<int>>();
            var byName = new Dictionary<string, List<ImportRow>>(StringComparer.Ordinal);
            foreach (var row in rows)
            {
                var name = ArabicNormalizer.Normalize(row.NameAr);
                if (name == null) continue;
                List<ImportRow> list;
                if (!byName.TryGetValue(name, out list)) { list = new List<ImportRow>(); byName[name] = list; }
                list.Add(row);
            }
            foreach (var kv in byName)
            {
                var group = kv.Value;
                for (int i = 0; i < group.Count; i++)
                {
                    for (int j = i + 1; j < group.Count; j++)
                    {
                        if (TellsThemApart(group[i], group[j])) continue;
                        AddLine(found, group[i].Line, group[j].Line);
                        AddLine(found, group[j].Line, group[i].Line);
                    }
                }
            }
            return found;
        }

        private static void AddLine(Dictionary<int, List<int>> found, int line, int other)
        {
            List<int> others;
            if (!found.TryGetValue(line, out others)) { others = new List<int>(); found[line] = others; }
            if (!others.Contains(other)) others.Add(other);
        }

        private static bool TellsThemApart(ImportRow a, ImportRow b)
        {
            if (a.ItemId != null && b.ItemId != null && !string.Equals(a.ItemId, b.ItemId, StringComparison.Ordinal)) return true;
            if (a.Barcode != null && b.Barcode != null && !string.Equals(a.Barcode, b.Barcode, StringComparison.Ordinal)) return true;
            if (a.Sku != null && b.Sku != null && !string.Equals(a.Sku, b.Sku, StringComparison.OrdinalIgnoreCase)) return true;
            var unitA = a.Unit ?? DefaultUnit;
            var unitB = b.Unit ?? DefaultUnit;
            if (!string.Equals(unitA, unitB, StringComparison.OrdinalIgnoreCase)) return true;
            for (int i = 0; i < SizeColumns.Length; i++)
            {
                string x, y;
                a.Extras.TryGetValue(SizeColumns[i], out x);
                b.Extras.TryGetValue(SizeColumns[i], out y);
                if (!string.Equals(x, y, StringComparison.Ordinal)) return true;
            }
            return false;
        }

        /// <summary>
        /// The one product a row is about when the name alone names several: the products that
        /// agree with the unit and the sizes this row states. Null unless exactly one is left,
        /// because anything else is still a guess.
        /// </summary>
        private static CatalogProductRecord NarrowByName(List<CatalogProductRecord> candidates, ImportRow row)
        {
            if (candidates == null || row.Unit == null) return null;
            CatalogProductRecord only = null;
            for (int i = 0; i < candidates.Count; i++)
            {
                var p = candidates[i];
                if (!string.Equals(p.Unit ?? DefaultUnit, row.Unit, StringComparison.OrdinalIgnoreCase)) continue;
                var sameSize = true;
                for (int c = 0; c < SizeColumns.Length; c++)
                {
                    string wanted;
                    if (!row.Extras.TryGetValue(SizeColumns[c], out wanted)) continue;
                    string held = null;
                    if (p.Extras != null) p.Extras.TryGetValue(SizeColumns[c], out held);
                    if (!string.Equals(wanted, held, StringComparison.Ordinal)) { sameSize = false; break; }
                }
                if (!sameSize) continue;
                if (only != null) return null;
                only = p;
            }
            return only;
        }

        private static string SameProductReason(List<int> alsoOn)
        {
            var lines = new List<string>();
            for (int i = 0; i < alsoOn.Count; i++) lines.Add(alsoOn[i].ToString());
            return "الصنف ده متكرر مرتين: الاسم موجود كمان في السطر " + string.Join(" والسطر ", lines)
                + ". حدد الباركود أو غيّر الاسم";
        }

        private static void Add(Dictionary<string, List<CatalogProductRecord>> map, string key, CatalogProductRecord p)
        {
            if (string.IsNullOrEmpty(key)) return;
            List<CatalogProductRecord> list;
            if (!map.TryGetValue(key, out list)) { list = new List<CatalogProductRecord>(); map[key] = list; }
            list.Add(p);
        }

        /// <summary>Same canonical form migration 400 gives a barcode: trim spaces, tabs and line breaks; blank becomes none.</summary>
        public static string CanonicalBarcode(string barcode)
        {
            var b = (barcode ?? "").Trim(' ', '\t', '\r', '\n');
            return b.Length == 0 ? null : b;
        }

        private static ImportRow ReadRow(CsvRecord record, Dictionary<string, int> col)
        {
            var row = new ImportRow { Line = record.Line };
            row.ItemId = Cell(record.Cells, col, "item_id");
            row.Barcode = CanonicalBarcode(Cell(record.Cells, col, "barcode"));
            row.Sku = Cell(record.Cells, col, "sku");
            row.NameAr = Cell(record.Cells, col, "name_ar");
            row.NameEn = Cell(record.Cells, col, "name_en");
            row.Category = Cell(record.Cells, col, "category");
            var unit = Cell(record.Cells, col, "unit");
            row.Unit = unit == null ? null : unit.ToLowerInvariant();
            row.ImageCell = Cell(record.Cells, col, "image");
            row.ImageUrlCell = Cell(record.Cells, col, "image_url");

            row.PriceCell = Cell(record.Cells, col, "price");
            row.CompareAtPriceCell = Cell(record.Cells, col, "compare_at_price");
            row.StockCell = Cell(record.Cells, col, "stock");
            row.AvailableCell = Cell(record.Cells, col, "available");

            decimal v;
            if (row.PriceCell != null && MoneyText.TryParse(row.PriceCell, out v)) row.Price = v;
            if (row.CompareAtPriceCell != null && MoneyText.TryParse(row.CompareAtPriceCell, out v)) row.CompareAtPrice = v;
            if (row.StockCell != null && MoneyText.TryParse(row.StockCell, out v)) row.Stock = v;

            for (int i = 0; i < PharmacyColumns.Length; i++)
            {
                var value = Cell(record.Cells, col, PharmacyColumns[i]);
                if (value != null) row.Extras[PharmacyColumns[i]] = value;
            }
            return row;
        }

        /// <summary>Whether a column holds a value on any data row, so a spare empty column stays quiet.</summary>
        private static bool ColumnHasValues(List<CsvRecord> records, int index)
        {
            for (int r = 1; r < records.Count; r++)
            {
                var cells = records[r].Cells;
                if (index < cells.Length && (cells[index] ?? "").Trim().Length > 0) return true;
            }
            return false;
        }

        /// <summary>A header this importer reads, case and surrounding space aside.</summary>
        private static bool IsKnownColumn(string name)
        {
            for (int i = 0; i < KnownColumns.Length; i++)
                if (string.Equals(KnownColumns[i], name, StringComparison.OrdinalIgnoreCase)) return true;
            for (int i = 0; i < PharmacyColumns.Length; i++)
                if (string.Equals(PharmacyColumns[i], name, StringComparison.OrdinalIgnoreCase)) return true;
            return false;
        }

        private static string Cell(string[] cells, Dictionary<string, int> col, string name)
        {
            int i;
            if (!col.TryGetValue(name, out i) || i >= cells.Length) return null;
            var v = (cells[i] ?? "").Trim();
            return v.Length == 0 ? null : v;
        }

        /// <summary>
        /// The license verdict the import judges by, read fail-closed the
        /// way SaleBuilder reads its provider: no provider, a null
        /// verdict, or a throwing provider is not a license. The verdict
        /// itself is judged by PharmacyLicenseState.IsLicensed — the
        /// server's approved flag is required, never recomputed here.
        /// </summary>
        private static bool LicensedNow(ImportOptions opts,
            out PharmacyLicenseState state, out DateTimeOffset nowUtc)
        {
            state = null;
            nowUtc = DateTimeOffset.UtcNow;
            try
            {
                if (opts != null && opts.Clock != null) nowUtc = opts.Clock();
                if (opts != null && opts.PharmacyLicenseProvider != null)
                    state = opts.PharmacyLicenseProvider();
            }
            catch
            {
                state = null;
            }
            return state != null && state.IsLicensed(nowUtc);
        }

        private static void Judge(ImportRow row, Dictionary<string, CatalogProductRecord> byId,
            Dictionary<string, List<CatalogProductRecord>> byBarcode,
            Dictionary<string, List<CatalogProductRecord>> bySku,
            Dictionary<string, List<CatalogProductRecord>> byName,
            Dictionary<string, List<int>> barcodeLines, Dictionary<string, List<int>> skuLines,
            ImportOptions opts, bool pharmacySupported, bool medicineAllowed, string licenseRefusalText)
        {
            // ---- the values the row fills in
            if (row.PriceCell != null && row.Price == null) Reject(row, "السعر \"" + row.PriceCell + "\" مش رقم");
            else if (row.Price != null && row.Price.Value < 0) Reject(row, "السعر بالسالب");
            if (row.CompareAtPriceCell != null && row.CompareAtPrice == null)
                Reject(row, "سعر المقارنة \"" + row.CompareAtPriceCell + "\" مش رقم");
            else if (row.CompareAtPrice != null && row.CompareAtPrice.Value < 0) Reject(row, "سعر المقارنة بالسالب");

            if (row.Unit != null && Array.IndexOf(Units, row.Unit) < 0)
                Reject(row, "الوحدة \"" + row.Unit + "\" مش معروفة؛ استخدم piece أو kg أو g أو litre أو pack");

            if (row.StockCell != null && row.Stock == null) Reject(row, "المخزون \"" + row.StockCell + "\" مش رقم");
            else if (row.Stock != null && row.Stock.Value < 0) Reject(row, "المخزون بالسالب");

            if (row.AvailableCell != null)
            {
                if (row.AvailableCell == "1") row.Available = true;
                else if (row.AvailableCell == "0") row.Available = false;
                else Reject(row, "available لازم تكون 1 أو 0");
            }

            // The medicine gate at the import door follows the shop's
            // license proof, exactly as AddLine does: one definition of
            // a medicine row (pharmacy columns, a name that declares
            // medicine, or a medicine category — the category declares
            // it too, a generic name under category=صيدلية is a medicine
            // row the name check alone never sees), and the proof
            // decides. Not approved: refused here, with the state's own
            // sentence. Approved: the row lands as declared medicine;
            // the pharmacy columns themselves still have no storage in
            // this catalogue, so they are named in a warning on the row
            // that lands — never dropped silently, never a reason to
            // refuse a licensed pharmacy its catalogue. Whether the
            // sink can hold the columns no longer decides permission;
            // it decides only what the warning must name, and Apply
            // still refuses a capability downgrade.
            if (IsMedicineRow(row))
            {
                if (!medicineAllowed)
                    Reject(row, MedicineRefusal(row, licenseRefusalText, pharmacySupported));
                else
                {
                    row.IsMedicine = true;
                    if (row.Extras.Count > 0 && !pharmacySupported)
                        row.Warnings.Add(PharmacyColumnsNotStored(row.Extras));
                }
            }

            if (row.Barcode != null && barcodeLines.ContainsKey(row.Barcode) && barcodeLines[row.Barcode].Count > 1)
            {
                // Name the other lines, the same way the duplicate-name refusal does. A refusal that
                // says "more than once in this file" leaves the shop to search a file of five hundred
                // rows for the other one, which is the work the preview exists to save him.
                var others = new List<string>();
                foreach (var line in barcodeLines[row.Barcode]) if (line != row.Line) others.Add(line.ToString());
                Reject(row, "الباركود " + row.Barcode + " متكرر، وموجود كمان في السطر " + string.Join(" والسطر ", others));
            }

            if (row.Sku != null && skuLines.ContainsKey(row.Sku) && skuLines[row.Sku].Count > 1)
            {
                // A sku is an identity, not a hint: two rows wearing one sku would otherwise
                // preview as two products and apply as one, the second silently overwriting
                // the first. Name the other lines, as the duplicate-barcode refusal does.
                var others = new List<string>();
                foreach (var line in skuLines[row.Sku]) if (line != row.Line) others.Add(line.ToString());
                Reject(row, "الـ sku " + row.Sku + " متكرر، وموجود كمان في السطر " + string.Join(" والسطر ", others));
            }

            // ---- which product the row is about; the first key that hits wins
            CatalogProductRecord byItemId = null, byBc = null, bySk = null, byNm = null;
            bool ambiguousSku = false, ambiguousName = false;
            if (row.ItemId != null) byId.TryGetValue(row.ItemId, out byItemId);
            if (row.Barcode != null)
            {
                List<CatalogProductRecord> l;
                if (byBarcode.TryGetValue(row.Barcode, out l) && l.Count > 0) byBc = l[0];
            }
            if (row.Sku != null)
            {
                List<CatalogProductRecord> l;
                if (bySku.TryGetValue(row.Sku, out l))
                {
                    if (l.Count == 1) bySk = l[0];
                    else ambiguousSku = true;
                }
            }
            var normName = ArabicNormalizer.Normalize(row.NameAr);
            if (normName != null)
            {
                List<CatalogProductRecord> l;
                if (byName.TryGetValue(normName, out l))
                {
                    if (l.Count == 1) byNm = l[0];
                    else ambiguousName = true;
                }
            }

            CatalogProductRecord match = null;
            string matchedBy = null;
            if (row.ItemId != null)
            {
                if (byItemId == null) Reject(row, "item_id " + row.ItemId + " مش صنف في المتجر ده");
                else { match = byItemId; matchedBy = "item_id"; }
            }
            if (byBc != null && match != null && !ReferenceEquals(match, byBc))
                Reject(row, "item_id والباركود بيشاوروا على صنفين مختلفين");
            if (match == null && byBc != null) { match = byBc; matchedBy = "barcode"; }
            if (ambiguousSku) Reject(row, "الـ sku " + row.Sku + " مستخدم في أكتر من صنف في المتجر: " + NamedList(bySku[row.Sku]));
            if (match == null && bySk != null) { match = bySk; matchedBy = "sku"; }
            if (match == null)
            {
                if (ambiguousName)
                {
                    // Two products under one name are two products the shop kept apart by their
                    // unit or their size - the same thing that lets the import take two rows with
                    // one name. A row that states its unit picks its own product out; a row that
                    // states nothing is still a guess, and the row is rejected rather than guessed.
                    var only = NarrowByName(byName[normName], row);
                    if (only != null) { match = only; matchedBy = "name_ar"; }
                    else Reject(row, "الاسم مطابق لأكتر من صنف في المتجر؛ ضيف باركود أو sku");
                }
                else if (byNm != null) { match = byNm; matchedBy = "name_ar"; }
            }

            if (match != null && row.Sku != null && bySk != null && !ReferenceEquals(bySk, match))
                Reject(row, "الـ sku " + row.Sku + " مستخدم لصنف تاني");

            // ---- counted units are whole; a decimal needs a weight or a volume
            if (row.Stock != null && row.Stock.Value >= 0)
            {
                var unit = row.Unit ?? (match != null ? match.Unit : null) ?? DefaultUnit;
                if (Array.IndexOf(WholeUnits, unit) >= 0 && row.Stock.Value != decimal.Truncate(row.Stock.Value))
                    Reject(row, "المخزون " + row.StockCell + " فيه كسور والوحدة " + unit + "؛ الكسور محتاجة kg أو g أو litre");
            }

            // ---- the picture
            ResolveImage(row, opts);

            // ---- what a new product needs
            if (match == null)
            {
                if (row.NameAr == null) Reject(row, "الصنف الجديد محتاج name_ar");
                if (row.PriceCell == null) Reject(row, "الصنف الجديد محتاج سعر");
                if (row.StockCell == null) row.StockUntracked = true;
            }

            if (row.Reasons.Count > 0) { row.State = ImportRowState.Rejected; return; }
            if (match == null) { row.State = ImportRowState.New; return; }

            row.ProductId = match.Id;
            row.MatchedBy = matchedBy;
            Compare(row, match);
            row.State = row.Changes.Count > 0 ? ImportRowState.Update : ImportRowState.Unchanged;
        }

        private static void ResolveImage(ImportRow row, ImportOptions opts)
        {
            if (row.ImageUrlCell != null)
            {
                var link = row.ImageUrlCell;
                if (link.StartsWith("https://", StringComparison.OrdinalIgnoreCase) ||
                    link.StartsWith("http://", StringComparison.OrdinalIgnoreCase))
                {
                    row.ImageRef = link;
                    row.ImageSource = "link";
                }
                else Reject(row, "image_url \"" + link + "\" مش لينك http");
                return;
            }
            if (row.ImageCell != null)
            {
                if (!HasImageExtension(row.ImageCell))
                {
                    Reject(row, "الصورة \"" + row.ImageCell + "\" مش من نوع .jpg أو .jpeg أو .png أو .webp");
                    return;
                }
                if (opts.ImageFiles == null)
                {
                    // No folder was handed over, so there is nothing to check the name against. The
                    // row lands without a picture and the preview says so: rejecting it would tell
                    // the shop his file is wrong when what happened is that the folder was never
                    // asked for, and a shipped template would refuse itself on first use.
                    row.Warnings.Add("مفيش فولدر صور متحدد، فالصنف ده هيتحفظ من غير صورته ("
                        + row.ImageCell + ")");
                    return;
                }
                var found = FindImage(row.ImageCell, opts.ImageFiles);
                if (found != null) { row.ImageRef = found; row.ImageSource = "file"; return; }
                Reject(row, "الصورة \"" + row.ImageCell + "\" مش موجودة في فولدر الصور");
                return;
            }
            if (opts.ImageFiles == null) return;

            var byBarcode = row.Barcode == null ? null : FindImageByStem(row.Barcode, opts.ImageFiles);
            if (byBarcode != null) { row.ImageRef = byBarcode; row.ImageSource = "barcode-file"; return; }
            var bySku = row.Sku == null ? null : FindImageByStem(row.Sku, opts.ImageFiles);
            if (bySku != null) { row.ImageRef = bySku; row.ImageSource = "sku-file"; }
        }

        private static bool HasImageExtension(string name)
        {
            for (int i = 0; i < ImageExtensions.Length; i++)
                if (name.EndsWith(ImageExtensions[i], StringComparison.OrdinalIgnoreCase)) return true;
            return false;
        }

        private static string FindImage(string name, IList<string> files)
        {
            if (files == null) return null;
            for (int i = 0; i < files.Count; i++)
                if (string.Equals(files[i], name, StringComparison.OrdinalIgnoreCase)) return files[i];
            return null;
        }

        private static string FindImageByStem(string stem, IList<string> files)
        {
            for (int i = 0; i < ImageExtensions.Length; i++)
            {
                var found = FindImage(stem + ImageExtensions[i], files);
                if (found != null) return found;
            }
            return null;
        }

        private static void Compare(ImportRow row, CatalogProductRecord p)
        {
            Text(row, p, "name_ar", row.NameAr, p.NameAr);
            Text(row, p, "name_en", row.NameEn, p.Name);
            Text(row, p, "category", row.Category, p.Category);
            Text(row, p, "unit", row.Unit, p.Unit);
            Text(row, p, "sku", row.Sku, p.Sku);
            // The barcode is a match key AND a value, and it was the second one that was
            // missing: a row naming a different barcode on a product that matched by its
            // item_id came back Unchanged, so the shop was told nothing would change and
            // found the product unscannable at the till. A blank barcode cell still leaves
            // the barcode alone, like every other blank cell.
            Text(row, p, "barcode", row.Barcode, p.Barcode);
            Picture(row, p);
            Money(row, p, "price", row.Price, p.Price);
            Money(row, p, "compare_at_price", row.CompareAtPrice, p.CompareAtPrice);
            Money(row, p, "stock", row.Stock, p.Stock);
            if (row.Available != null && row.Available.Value != p.Available)
                row.Changes.Add(new ImportFieldChange
                {
                    Field = "available",
                    OldValue = p.Available ? "1" : "0",
                    NewValue = row.Available.Value ? "1" : "0",
                });
            // A medicine row meeting a product the catalogue holds as
            // generic is a change: without it the row previews as
            // unchanged and the flag never lands. The import never
            // clears the flag — a file that stops declaring medicine
            // does not undeclare a product the server flagged.
            if (row.IsMedicine && !p.IsMedicine)
                row.Changes.Add(new ImportFieldChange
                {
                    Field = "is_medicine",
                    OldValue = "0",
                    NewValue = "1",
                });
            foreach (var kv in row.Extras)
            {
                string old = null;
                if (p.Extras != null) p.Extras.TryGetValue(kv.Key, out old);
                if (!string.Equals(old, kv.Value, StringComparison.Ordinal))
                    row.Changes.Add(new ImportFieldChange { Field = kv.Key, OldValue = old, NewValue = kv.Value });
            }
        }

        /// <summary>
        /// The picture the row names against the picture the catalogue holds. A picture that came
        /// from the images folder is kept with the till as a copy, so the catalogue holds a path
        /// ("...\pictures\bag.jpg") while the row holds the name the shop typed ("bag.jpg"). They
        /// are the same picture, and comparing them as text made every re-import of the same file
        /// report an update on every row that has one - a preview that cries update on a no-op
        /// teaches the shop to stop reading it.
        /// </summary>
        private static void Picture(ImportRow row, CatalogProductRecord p)
        {
            if (row.ImageRef == null) return;
            if (SamePicture(row, p.ImageUrl)) return;
            row.Changes.Add(new ImportFieldChange { Field = "image", OldValue = p.ImageUrl, NewValue = row.ImageRef });
        }

        private static bool SamePicture(ImportRow row, string stored)
        {
            if (stored == null) return false;
            if (string.Equals(row.ImageRef, stored, StringComparison.Ordinal)) return true;
            var fromFolder = row.ImageSource == "file" || row.ImageSource == "barcode-file" || row.ImageSource == "sku-file";
            // Only a file picture is read by its name, and only against another file: a stored
            // LINK is a link, and reading it by its last segment would call two different
            // pictures the same one.
            if (!fromFolder) return false;
            if (stored.StartsWith("http://", StringComparison.OrdinalIgnoreCase) ||
                stored.StartsWith("https://", StringComparison.OrdinalIgnoreCase)) return false;
            return string.Equals(row.ImageRef, LastSegment(stored), StringComparison.OrdinalIgnoreCase);
        }

        private static string LastSegment(string path)
        {
            if (path == null) return null;
            var cut = path.LastIndexOfAny(new[] { '/', '\\' });
            return cut < 0 ? path : path.Substring(cut + 1);
        }

        private static void Text(ImportRow row, CatalogProductRecord p, string field, string value, string current)
        {
            if (value == null) return;
            if (string.Equals(value, current, StringComparison.Ordinal)) return;
            row.Changes.Add(new ImportFieldChange { Field = field, OldValue = current, NewValue = value });
        }

        private static void Money(ImportRow row, CatalogProductRecord p, string field, decimal? value, decimal? current)
        {
            if (value == null) return;
            if (current != null && current.Value == value.Value) return;
            row.Changes.Add(new ImportFieldChange
            {
                Field = field,
                OldValue = current == null ? null : MoneyText.Money(current.Value),
                NewValue = MoneyText.Money(value.Value),
            });
        }

        /// <summary>
        /// Whether this row counts as medicine at the import door: it
        /// fills pharmacy columns, a name declares medicine, or the
        /// category does (read with the name terms and the category
        /// terms together, so مضاد حيوي and صيدلية both declare it).
        /// One definition for the preview and the write boundary.
        /// </summary>
        private static bool IsMedicineRow(ImportRow row)
        {
            return row.Extras.Count > 0 ||
                MedicineGate.NameDeclaresMedicine(row.NameAr) ||
                MedicineGate.NameDeclaresMedicine(row.NameEn) ||
                MedicineGate.NameDeclaresMedicine(row.Category) ||
                ProductCreator.IsMedicineCategory(row.Category);
        }

        /// <summary>
        /// The refusal for a medicine row under a proof that does not
        /// hold: the row named the way the shop wrote it, the license
        /// state's own sentence, and — when the row fills pharmacy
        /// columns this catalogue cannot hold — those columns named
        /// too. One text for the preview (Judge) and the write boundary
        /// (CannotKeep), so the two surfaces cannot drift.
        /// </summary>
        private static string MedicineRefusal(ImportRow row, string licenseRefusalText, bool pharmacySupported)
        {
            var ar = MedicineGate.NameDeclaresMedicine(row.NameAr);
            var en = MedicineGate.NameDeclaresMedicine(row.NameEn);
            var category = MedicineGate.NameDeclaresMedicine(row.Category) ||
                ProductCreator.IsMedicineCategory(row.Category);
            string text;
            if (ar || en || category)
                text = "الصنف \"" + (ar ? row.NameAr : en ? row.NameEn : row.Category)
                    + "\" اسمه دوائي أو تصنيفه دوائي، واستيراده مرفوض من غير اعتماد ترخيص صيدلية معتمد. "
                    + licenseRefusalText;
            else
                text = licenseRefusalText;
            if (row.Extras.Count > 0 && !pharmacySupported)
                text = text + " " + PharmacyNotSupported(row.Extras);
            return text;
        }

        /// <summary>
        /// Approved medicine rows this catalogue can tell apart only by
        /// size columns it cannot store (concentration 100 vs 200, no
        /// barcode, sku or item id): landing both keeps two products
        /// the next import cannot tell apart, so the rows are refused
        /// until each carries a retained identifier. A single such row
        /// lands with the columns warning, and rows a retained key
        /// already tells apart are untouched. Runs only where the
        /// columns would actually be discarded.
        /// </summary>
        private static void RefuseRowsToldApartOnlyByDiscardedSizes(
            ImportPreview preview, bool pharmacySupported)
        {
            if (pharmacySupported || !preview.MedicineAllowed) return;
            var byName = new Dictionary<string, List<ImportRow>>(StringComparer.Ordinal);
            foreach (var row in preview.Rows)
            {
                if (row.State != ImportRowState.New || !row.IsMedicine) continue;
                if (row.Barcode != null || row.Sku != null || row.ItemId != null) continue;
                var name = ArabicNormalizer.Normalize(row.NameAr);
                if (name == null) continue;
                List<ImportRow> list;
                if (!byName.TryGetValue(name, out list))
                {
                    list = new List<ImportRow>();
                    byName[name] = list;
                }
                list.Add(row);
            }
            foreach (var group in byName.Values)
            {
                if (group.Count < 2) continue;
                for (int i = 0; i < group.Count; i++)
                {
                    for (int j = i + 1; j < group.Count; j++)
                    {
                        if (RetainedTellsApart(group[i], group[j])) continue;
                        if (!SizeTellsApart(group[i], group[j])) continue;
                        RejectDiscardedSizeRow(group[i]);
                        RejectDiscardedSizeRow(group[j]);
                    }
                }
            }
        }

        private static void RejectDiscardedSizeRow(ImportRow row)
        {
            Reject(row, "الأصناف دي بتتفرق عن بعض بس بأعمدة صيدلية الكاشير لسه مش بيحفظها " +
                "(زى التركيز)، فمش هتفضل معروفة في الاستيراد الجاى — ضيف باركود أو sku لكل صنف");
            row.State = ImportRowState.Rejected;
        }

        /// <summary>Keys this catalogue keeps that already tell two rows apart.</summary>
        private static bool RetainedTellsApart(ImportRow a, ImportRow b)
        {
            if (a.ItemId != null && b.ItemId != null &&
                !string.Equals(a.ItemId, b.ItemId, StringComparison.Ordinal)) return true;
            if (a.Barcode != null && b.Barcode != null &&
                !string.Equals(a.Barcode, b.Barcode, StringComparison.Ordinal)) return true;
            if (a.Sku != null && b.Sku != null &&
                !string.Equals(a.Sku, b.Sku, StringComparison.OrdinalIgnoreCase)) return true;
            var unitA = a.Unit ?? DefaultUnit;
            var unitB = b.Unit ?? DefaultUnit;
            return !string.Equals(unitA, unitB, StringComparison.OrdinalIgnoreCase);
        }

        private static bool SizeTellsApart(ImportRow a, ImportRow b)
        {
            for (int i = 0; i < SizeColumns.Length; i++)
            {
                string x, y;
                a.Extras.TryGetValue(SizeColumns[i], out x);
                b.Extras.TryGetValue(SizeColumns[i], out y);
                if (!string.Equals(x, y, StringComparison.Ordinal)) return true;
            }
            return false;
        }

        /// <summary>
        /// A file that fills a pharmacy column, imported into a catalogue that has nowhere to put it.
        /// Refused, in the shop's words, naming the columns it would have lost: a row that lands with
        /// five of its columns dropped is a row that teaches the shop his data is half-kept.
        /// </summary>
        private static string PharmacyNotSupported(Dictionary<string, string> filled)
        {
            var names = new List<string>();
            for (int i = 0; i < PharmacyColumns.Length; i++)
                if (filled.ContainsKey(PharmacyColumns[i])) names.Add(PharmacyColumns[i]);
            return "الكاشير مش بياخد كتالوج صيدلية لسه، والأعمدة دي ملهاش مكان فيه: "
                + string.Join(", ", names) + "، فمحصلش استيراد";
        }

        /// <summary>
        /// A licensed pharmacy's row that fills pharmacy columns this
        /// catalogue cannot store yet. The row lands as declared
        /// medicine; the columns are named, not silently dropped (the
        /// PictureFileNotCopied pattern).
        /// </summary>
        private static string PharmacyColumnsNotStored(Dictionary<string, string> filled)
        {
            var names = new List<string>();
            for (int i = 0; i < PharmacyColumns.Length; i++)
                if (filled.ContainsKey(PharmacyColumns[i])) names.Add(PharmacyColumns[i]);
            return "الصنف هيتحفظ كدواء، لكن أعمدة الصيدلية دي لسه ملهاش مكان في الكاشير ومش هتتحفظ: "
                + string.Join(", ", names);
        }

        /// <summary>
        /// A picture that came out of the images folder, in a catalogue that stores a link rather
        /// than a file. The row still lands - a product without its picture is still the product -
        /// but the door says which rows will be missing one, in the shop's words, so nobody finds
        /// out at the till.
        /// </summary>
        private static string PictureFileNotCopied(string file)
        {
            return "صورة \"" + (file ?? "") + "\" من الفولدر مش هتتحفظ في الكاشير لسه؛ الصنف هيتحفظ من غير صورة";
        }

        private static void Reject(ImportRow row, string reason)
        {
            if (!row.Reasons.Contains(reason)) row.Reasons.Add(reason);
        }
    }
}
