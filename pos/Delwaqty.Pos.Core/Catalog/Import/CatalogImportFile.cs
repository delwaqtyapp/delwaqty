using System;
using System.Collections.Generic;

namespace Delwaqty.Pos.Core.Catalog.Import
{
    /// <summary>
    /// The file as read: the header, the columns the contract does not define, and the
    /// body records. A file-level error is a file that cannot be read at all - not UTF-8,
    /// no header, no name_ar column - and it stops the import before a single row is
    /// judged, because without a header there are no rows to judge.
    /// </summary>
    public sealed class CatalogImportFile
    {
        public string FileError;
        /// <summary>Header cells in file order, lower-cased and trimmed; "" for a blank one.</summary>
        public List<string> Headers = new List<string>();
        /// <summary>Columns present in the file that the contract does not define: reported, never a rejection.</summary>
        public List<string> IgnoredColumns = new List<string>();
        public List<CsvRecord> Records = new List<CsvRecord>();
        public Dictionary<string, int> Map = new Dictionary<string, int>(StringComparer.Ordinal);

        public bool HasColumn(string name)
        {
            return name != null && Map.ContainsKey(name);
        }

        public int ColumnIndex(string name)
        {
            int index;
            return name != null && Map.TryGetValue(name, out index) ? index : -1;
        }

        /// <summary>
        /// One cell by column name. A column the file does not carry, and a row that stops
        /// short of it, both read as null - a missing trailing cell is a blank cell, which
        /// is what Excel writes for a row whose last values are empty.
        /// </summary>
        public string Cell(CsvRecord record, string name)
        {
            if (record == null) return null;
            var index = ColumnIndex(name);
            return index >= 0 && index < record.Cells.Count ? record.Cells[index] : null;
        }
    }

    public static class CatalogImportParser
    {
        /// <summary>The columns the contract defines, shop and pharmacy.</summary>
        public static readonly string[] KnownColumns =
        {
            "barcode", "name_ar", "name_en", "category", "unit", "price", "compare_at_price",
            "stock", "image", "image_url", "sku", "available",
            "scientific_name", "form", "concentration", "pack_size", "prescription",
        };

        /// <summary>Two columns the file cannot do without; everything else has a default.</summary>
        public static readonly string[] RequiredColumns = { "name_ar", "price" };

        public static CatalogImportFile Parse(byte[] bytes)
        {
            string error;
            var text = CatalogImportCsv.Decode(bytes, out error);
            if (error != null) return new CatalogImportFile { FileError = error };
            return ParseText(text);
        }

        public static CatalogImportFile ParseText(string text)
        {
            var file = new CatalogImportFile();
            if (string.IsNullOrEmpty(text))
            {
                file.FileError = CatalogImportMessages.FileEmpty;
                return file;
            }
            var table = CatalogImportCsv.Read(text);
            if (table.UnterminatedQuoteLine > 0)
            {
                file.FileError = CatalogImportMessages.UnterminatedQuote(table.UnterminatedQuoteLine);
                return file;
            }

            var headerAt = -1;
            for (var i = 0; i < table.Records.Count; i++)
            {
                if (!AllBlank(table.Records[i].Cells))
                {
                    headerAt = i;
                    break;
                }
            }
            if (headerAt < 0)
            {
                file.FileError = CatalogImportMessages.NoHeader;
                return file;
            }

            var header = table.Records[headerAt];
            if (header.Cells.Count == 1)
            {
                // One "column" holding the whole line is the signature of the wrong
                // delimiter, and it is worth naming rather than reporting a missing column.
                var only = header.Cells[0] ?? "";
                if (only.IndexOf(';') >= 0)
                {
                    file.FileError = CatalogImportMessages.SemicolonSeparated;
                    return file;
                }
                if (only.IndexOf('\t') >= 0)
                {
                    file.FileError = CatalogImportMessages.TabSeparated;
                    return file;
                }
            }

            foreach (var raw in header.Cells)
            {
                var name = NormalizeHeader(raw);
                file.Headers.Add(name);
                if (name.Length == 0) continue;
                if (Array.IndexOf(KnownColumns, name) < 0)
                {
                    if (!file.IgnoredColumns.Contains(name)) file.IgnoredColumns.Add(name);
                    continue;
                }
                if (file.Map.ContainsKey(name))
                {
                    file.FileError = CatalogImportMessages.DuplicateColumn(name);
                    return file;
                }
                file.Map[name] = file.Headers.Count - 1;
            }

            foreach (var required in RequiredColumns)
            {
                if (!file.Map.ContainsKey(required))
                {
                    file.FileError = CatalogImportMessages.MissingColumn(required);
                    return file;
                }
            }

            for (var i = headerAt + 1; i < table.Records.Count; i++)
            {
                var record = table.Records[i];
                if (AllBlank(record.Cells)) continue;
                file.Records.Add(record);
            }
            return file;
        }

        private static string NormalizeHeader(string raw)
        {
            if (raw == null) return "";
            return raw.Replace("\uFEFF", "").Trim().ToLowerInvariant();
        }

        private static bool AllBlank(List<string> cells)
        {
            foreach (var cell in cells)
            {
                if (CatalogImportText.Trim(cell) != null) return false;
            }
            return true;
        }
    }
}
