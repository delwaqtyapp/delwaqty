using System.Collections.Generic;
using System.Text;

namespace Delwaqty.Pos.Core.Import
{
    /// <summary>One record of the file, with the physical line it starts on.</summary>
    public sealed class CsvRecord
    {
        /// <summary>1-based line in the file where this record starts (the header is line 1).</summary>
        public int Line;
        public string[] Cells;
    }

    /// <summary>
    /// RFC 4180 reader for the catalogue file.
    ///
    /// Excel writes a UTF-8 BOM on every file it saves, and a BOM left on the first
    /// header name turns "name_ar" into "\uFEFFname_ar" - which is the most common
    /// reason a correct file is refused. The BOM is stripped here so no caller has
    /// to know about it.
    ///
    /// A quoted cell may hold commas, doubled quotes ("") and line breaks. Records
    /// whose every cell is blank are dropped: Excel pads files with them, and a blank
    /// line is not a row the shop has to fix. The line number is the physical line, so
    /// a cell that contains a line break still reports where the row begins.
    /// </summary>
    public static class CsvReader
    {
        public static List<CsvRecord> Parse(string text)
        {
            var records = new List<CsvRecord>();
            if (text == null) return records;
            if (text.Length > 0 && text[0] == '\uFEFF') text = text.Substring(1);

            var cells = new List<string>();
            var cell = new StringBuilder();
            bool quoted = false;
            bool cellStarted = false;
            int line = 1;
            int recordLine = 1;

            for (int i = 0; i < text.Length; i++)
            {
                char c = text[i];
                if (quoted)
                {
                    if (c == '"')
                    {
                        if (i + 1 < text.Length && text[i + 1] == '"') { cell.Append('"'); i++; }
                        else quoted = false;
                    }
                    else
                    {
                        if (c == '\n') line++;
                        cell.Append(c);
                    }
                    continue;
                }

                if (c == '"' && !cellStarted) { quoted = true; cellStarted = true; continue; }
                if (c == ',') { cells.Add(cell.ToString()); cell.Length = 0; cellStarted = false; continue; }
                if (c == '\r' || c == '\n')
                {
                    if (c == '\r' && i + 1 < text.Length && text[i + 1] == '\n') i++;
                    cells.Add(cell.ToString());
                    cell.Length = 0;
                    cellStarted = false;
                    Add(records, cells, recordLine);
                    cells.Clear();
                    line++;
                    recordLine = line;
                    continue;
                }
                cell.Append(c);
                cellStarted = true;
            }

            if (cellStarted || cells.Count > 0 || cell.Length > 0)
            {
                cells.Add(cell.ToString());
                Add(records, cells, recordLine);
            }
            return records;
        }

        private static void Add(List<CsvRecord> records, List<string> cells, int line)
        {
            var blank = true;
            for (int i = 0; i < cells.Count; i++)
            {
                if ((cells[i] ?? "").Trim().Length != 0) { blank = false; break; }
            }
            if (blank) return;
            records.Add(new CsvRecord { Line = line, Cells = cells.ToArray() });
        }
    }
}
