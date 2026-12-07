using System;
using System.Collections.Generic;
using System.Globalization;
using Delwaqty.Pos.Core.Sales;

namespace Delwaqty.Pos.Core.Catalog.Import
{
    /// <summary>One value the import would change, as the merchant reads it: old, arrow, new.</summary>
    public sealed class CatalogImportChange
    {
        public string Column;
        public string Label;
        /// <summary>Null when there was nothing before: a new product, or a column that is new to us.</summary>
        public string Old;
        public string New;
    }

    /// <summary>One row of the preview: what it would do, why it cannot, or what changes.</summary>
    public sealed class CatalogImportPreviewRow
    {
        public CatalogImportRow Row;
        public List<CatalogImportChange> Changes = new List<CatalogImportChange>();
        /// <summary>Columns this row carries that the till cannot store yet.</summary>
        public List<string> NotStored = new List<string>();
        /// <summary>The line the merchant scans, in his own words.</summary>
        public string Summary;

        public bool HasChanges
        {
            get { return Changes.Count > 0; }
        }
    }

    /// <summary>
    /// The preview: the thing a merchant reads before anything is written. It exists because
    /// a file of 400 rows is not something anybody checks by eye, so the preview has to do the
    /// checking - it counts what is new, what changes, what fails and why, and it names the
    /// columns it read but cannot store, because a value that vanishes without a word is
    /// worse than one that is refused.
    ///
    /// Every change is old value to new value, and a blank cell is not a change: the contract's
    /// rule that a blank never blanks a value is applied here, where the merchant can see it.
    /// </summary>
    public sealed class CatalogImportPreview
    {
        public string FileError;
        public List<CatalogImportPreviewRow> Rows = new List<CatalogImportPreviewRow>();
        public List<string> IgnoredColumns = new List<string>();
        /// <summary>Columns the file carried that the till has nowhere to put, in contract order.</summary>
        public List<string> NotStoredColumns = new List<string>();
        public int NewCount;
        public int UpdateCount;
        public int UnchangedCount;
        public int RejectedCount;
        public bool CanApply;

        /// <summary>
        /// Build the preview for a plan. storedColumns is the set of contract columns the
        /// applier will actually write; anything the file carries outside that set is
        /// reported rather than dropped. Pass null for what the local model holds today.
        /// </summary>
        public static CatalogImportPreview Build(CatalogImportPlan plan, HashSet<string> storedColumns)
        {
            var preview = new CatalogImportPreview();
            if (plan == null)
            {
                preview.FileError = CatalogImportMessages.FileEmpty;
                return preview;
            }
            var stored = storedColumns ?? StoredByLocalModel();
            preview.FileError = plan.FileError;
            preview.IgnoredColumns.AddRange(plan.IgnoredColumns);
            preview.CanApply = plan.CanApply;
            if (plan.FileError != null) return preview;

            var fields = FieldSet();
            var notStored = new List<string>();
            foreach (var row in plan.Rows)
            {
                var line = new CatalogImportPreviewRow { Row = row };
                if (row.State == CatalogImportState.Rejected)
                {
                    preview.RejectedCount++;
                    line.Summary = Line(row.Line) + ": " + row.ReasonText;
                    preview.Rows.Add(line);
                    continue;
                }

                foreach (var field in fields)
                {
                    var value = field.New(row);
                    if (value == null) continue;
                    if (!stored.Contains(field.Column))
                    {
                        var label = field.Label + " (" + field.Column + ")";
                        if (!line.NotStored.Contains(label)) line.NotStored.Add(label);
                        if (!notStored.Contains(label)) notStored.Add(label);
                        continue;
                    }
                    var old = field.Old(row.Existing);
                    if (old == value) continue;
                    line.Changes.Add(new CatalogImportChange
                    {
                        Column = field.Column,
                        Label = field.Label,
                        Old = old,
                        New = value,
                    });
                }

                var name = row.NameAr ?? row.Barcode ?? "";
                if (row.State == CatalogImportState.New)
                {
                    preview.NewCount++;
                    line.Summary = Line(row.Line) + ": صنف جديد " + name;
                }
                else if (line.HasChanges)
                {
                    preview.UpdateCount++;
                    line.Summary = Line(row.Line) + ": تعديل " + name + " (" + line.Changes.Count + ")";
                }
                else
                {
                    preview.UnchangedCount++;
                    line.Summary = Line(row.Line) + ": مفيش تغيير " + name;
                }
                preview.Rows.Add(line);
            }
            preview.NotStoredColumns.AddRange(notStored);
            return preview;
        }

        /// <summary>
        /// Every column the till's own products table holds, which since the local extension is
        /// every column the contract defines. name_en is stored in the name column the way
        /// ProductCreator writes it; image is the file name of the picture copied into the
        /// shop's own folder. The mechanism stays even though nothing is currently left over:
        /// a column that the till cannot store yet - one the server has and the cashier does
        /// not, or a new contract column - has to be reported rather than dropped, and that is
        /// what this set is for.
        /// </summary>
        public static HashSet<string> StoredByLocalModel()
        {
            var set = new HashSet<string>(StringComparer.Ordinal);
            set.Add("barcode");
            set.Add("name_ar");
            set.Add("name_en");
            set.Add("price");
            set.Add("stock");
            set.Add("unit");
            set.Add("category");
            set.Add("image");
            set.Add("image_url");
            set.Add("compare_at_price");
            set.Add("sku");
            set.Add("available");
            set.Add("scientific_name");
            set.Add("form");
            set.Add("concentration");
            set.Add("pack_size");
            set.Add("prescription");
            return set;
        }

        private static string Line(int line)
        {
            return "سطر " + line.ToString(CultureInfo.InvariantCulture);
        }

        private static string Money(decimal value)
        {
            return value.ToString("0.00", CultureInfo.InvariantCulture);
        }

        private static string Number(decimal value)
        {
            return value.ToString("0.###", CultureInfo.InvariantCulture);
        }

        /// <summary>
        /// The unit as the receipt names it. The mapping lives in SaleLine because the till
        /// already has one, and a second table here would eventually disagree with it.
        /// </summary>
        private static string UnitLabel(string unit)
        {
            var label = new SaleLine { Unit = unit }.UnitLabel;
            return string.IsNullOrEmpty(label) ? "قطعة" : label;
        }

        private sealed class Field
        {
            public string Column;
            public string Label;
            /// <summary>What the till holds now; null when there was nothing.</summary>
            public Func<RetailProduct, string> Old;
            /// <summary>What the row says; null when the row did not say.</summary>
            public Func<CatalogImportRow, string> New;
        }

        private static List<Field> FieldSet()
        {
            var fields = new List<Field>();
            fields.Add(new Field
            {
                Column = "name_ar", Label = "الاسم العربي",
                Old = p => p == null ? null : p.NameAr,
                New = r => r.NameAr,
            });
            fields.Add(new Field
            {
                Column = "name_en", Label = "الاسم الإنجليزي",
                Old = p => p == null ? null : p.Name,
                New = r => r.NameEn,
            });
            fields.Add(new Field
            {
                Column = "price", Label = "السعر",
                Old = p => p == null ? null : Money(p.Price),
                New = r => r.Price.HasValue ? Money(r.Price.Value) : null,
            });
            fields.Add(new Field
            {
                Column = "stock", Label = "الكمية",
                Old = p => p == null || !p.Stock.HasValue ? null : Number(p.Stock.Value),
                New = r => r.Stock.HasValue ? Number(r.Stock.Value) : null,
            });
            fields.Add(new Field
            {
                Column = "unit", Label = "الوحدة",
                Old = p => p == null ? null : UnitLabel(p.Unit),
                New = r => r.Unit != null ? UnitLabel(r.Unit) : null,
            });
            fields.Add(new Field
            {
                Column = "barcode", Label = "الباركود",
                Old = p => p == null ? null : p.Barcode,
                New = r => r.Barcode,
            });
            fields.Add(new Field
            {
                Column = "category", Label = "التصنيف",
                Old = p => null,
                New = r => r.Category,
            });
            fields.Add(new Field
            {
                Column = "image", Label = "الصورة",
                Old = p => null,
                New = r => r.Image,
            });
            fields.Add(new Field
            {
                Column = "image_url", Label = "رابط الصورة",
                Old = p => null,
                New = r => r.ImageUrl,
            });
            fields.Add(new Field
            {
                Column = "compare_at_price", Label = "السعر قبل الخصم",
                Old = p => null,
                New = r => r.CompareAtPrice.HasValue ? Money(r.CompareAtPrice.Value) : null,
            });
            fields.Add(new Field
            {
                Column = "sku", Label = "كود الصنف",
                Old = p => null,
                New = r => r.Sku,
            });
            fields.Add(new Field
            {
                Column = "available", Label = "متاح",
                Old = p => null,
                New = r => r.AvailableGiven ? (r.Available ? "1" : "0") : null,
            });
            fields.Add(new Field
            {
                Column = "scientific_name", Label = "الاسم العلمي",
                Old = p => null,
                New = r => r.ScientificName,
            });
            fields.Add(new Field
            {
                Column = "form", Label = "الشكل",
                Old = p => null,
                New = r => r.Form,
            });
            fields.Add(new Field
            {
                Column = "concentration", Label = "التركيز",
                Old = p => null,
                New = r => r.Concentration,
            });
            fields.Add(new Field
            {
                Column = "pack_size", Label = "حجم العلبة",
                Old = p => null,
                New = r => r.PackSize,
            });
            fields.Add(new Field
            {
                Column = "prescription", Label = "بوصفة",
                Old = p => null,
                New = r => r.Prescription.HasValue ? (r.Prescription.Value ? "1" : "0") : null,
            });
            return fields;
        }
    }
}
