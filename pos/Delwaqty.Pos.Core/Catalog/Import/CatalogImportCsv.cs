using System;
using System.Collections.Generic;
using System.Text;

namespace Delwaqty.Pos.Core.Catalog.Import
{
    /// <summary>One record of the file, with the line it starts on.</summary>
    public sealed class CsvRecord
    {
        public int Line;
        public List<string> Cells = new List<string>();
    }

    public sealed class CsvTable
    {
        public List<CsvRecord> Records = new List<CsvRecord>();
        /// <summary>0 when every quote closes; otherwise the line the open one started on.</summary>
        public int UnterminatedQuoteLine;
    }

    /// <summary>
    /// The CSV the contract describes: UTF-8, comma separated, one header row, quoted
    /// fields where the value contains a comma or a quote. Written by hand rather than
    /// pulled from a package because the installer carries no CSV library and a shop's
    /// file is the one thing that must not depend on a package the till does not have.
    ///
    /// Line numbers are carried on every record because they are the only thing a merchant
    /// can act on: "row 214 has no price" is fixable, "some row has no price" is not. A
    /// quoted cell may hold a line break, so a record's line is where it starts.
    /// </summary>
    public static class CatalogImportCsv
    {
        /// <summary>
        /// Bytes to text, refusing the two files a shop will actually produce and cannot
        /// import: UTF-16 (Excel's "Unicode text") and anything that is not valid UTF-8
        /// (an Arabic CSV saved in a legacy code page reads as garbage, and garbage
        /// imports as products with broken names).
        /// </summary>
        public static string Decode(byte[] bytes, out string error)
        {
            error = null;
            if (bytes == null || bytes.Length == 0)
            {
                error = CatalogImportMessages.FileEmpty;
                return null;
            }
            if (bytes.Length >= 2 && ((bytes[0] == 0xFF && bytes[1] == 0xFE) || (bytes[0] == 0xFE && bytes[1] == 0xFF)))
            {
                error = CatalogImportMessages.FileUtf16;
                return null;
            }
            // UTF-16 without a byte-order mark is what a "Unicode text" export sometimes is,
            // and it decodes as valid UTF-8 full of NUL characters - which would then be
            // reported as a missing column instead of as the wrong encoding it is. A UTF-16
            // file of Latin text is half NUL bytes; UTF-8 Arabic carries none.
            var sample = bytes.Length < 1024 ? bytes.Length : 1024;
            var nuls = 0;
            for (var i = 0; i < sample; i++)
            {
                if (bytes[i] == 0) nuls++;
            }
            if (sample >= 4 && nuls * 4 >= sample)
            {
                error = CatalogImportMessages.FileUtf16;
                return null;
            }
            var start = 0;
            if (bytes.Length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) start = 3;
            try
            {
                // throwOnInvalidBytes: a file that is not UTF-8 is refused with a reason
                // rather than decoded into replacement characters and imported.
                var text = new UTF8Encoding(false, true).GetString(bytes, start, bytes.Length - start);
                if (text.Length == 0)
                {
                    error = CatalogImportMessages.FileEmpty;
                    return null;
                }
                return text;
            }
            catch (DecoderFallbackException)
            {
                error = CatalogImportMessages.FileNotUtf8;
                return null;
            }
        }

        public static CsvTable Read(string text)
        {
            var table = new CsvTable();
            if (string.IsNullOrEmpty(text)) return table;

            var cells = new List<string>();
            var cell = new StringBuilder();
            var quoted = false;
            var sawAnything = false;
            var line = 1;
            var recordLine = 1;
            var i = 0;
            while (i < text.Length)
            {
                var c = text[i];
                if (quoted)
                {
                    if (c == '"')
                    {
                        if (i + 1 < text.Length && text[i + 1] == '"')
                        {
                            cell.Append('"');
                            i += 2;
                            continue;
                        }
                        quoted = false;
                        i++;
                        continue;
                    }
                    if (c == '\n') line++;
                    cell.Append(c);
                    i++;
                    continue;
                }
                if (c == '"' && cell.Length == 0)
                {
                    quoted = true;
                    sawAnything = true;
                    i++;
                    continue;
                }
                if (c == ',')
                {
                    cells.Add(cell.ToString());
                    cell.Length = 0;
                    sawAnything = true;
                    i++;
                    continue;
                }
                if (c == '\r' || c == '\n')
                {
                    if (c == '\r' && i + 1 < text.Length && text[i + 1] == '\n') i++;
                    cells.Add(cell.ToString());
                    cell.Length = 0;
                    table.Records.Add(new CsvRecord { Line = recordLine, Cells = cells });
                    cells = new List<string>();
                    sawAnything = false;
                    i++;
                    line++;
                    recordLine = line;
                    continue;
                }
                cell.Append(c);
                sawAnything = true;
                i++;
            }

            if (quoted)
            {
                table.UnterminatedQuoteLine = recordLine;
                return table;
            }
            if (sawAnything || cell.Length > 0 || cells.Count > 0)
            {
                cells.Add(cell.ToString());
                table.Records.Add(new CsvRecord { Line = recordLine, Cells = cells });
            }
            return table;
        }
    }
}
