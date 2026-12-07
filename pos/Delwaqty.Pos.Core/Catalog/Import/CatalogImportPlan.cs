using System.Collections.Generic;

namespace Delwaqty.Pos.Core.Catalog.Import
{
    /// <summary>
    /// The result of reading and judging one file: every row with its state, and the file's
    /// own verdict. Nothing here has been written. The three counts are what a merchant is
    /// shown before he presses apply, and CanApply is the one place that decides whether
    /// there is anything to press it for.
    /// </summary>
    public sealed class CatalogImportPlan
    {
        public string FileError;
        public List<CatalogImportRow> Rows = new List<CatalogImportRow>();
        public List<string> IgnoredColumns = new List<string>();

        public List<CatalogImportRow> NewRows { get { return Pick(CatalogImportState.New); } }
        public List<CatalogImportRow> UpdatedRows { get { return Pick(CatalogImportState.Update); } }
        public List<CatalogImportRow> RejectedRows { get { return Pick(CatalogImportState.Rejected); } }
        public int NewCount { get { return NewRows.Count; } }
        public int UpdateCount { get { return UpdatedRows.Count; } }
        public int RejectedCount { get { return RejectedRows.Count; } }

        /// <summary>
        /// A file with rejected rows can still be applied: the contract settles that a
        /// rejected row never stops the good rows, and the merchant re-imports after fixing
        /// the file, matching by barcode. A file-level error cannot.
        /// </summary>
        public bool CanApply
        {
            get { return FileError == null && NewCount + UpdateCount > 0; }
        }

        private List<CatalogImportRow> Pick(CatalogImportState state)
        {
            var list = new List<CatalogImportRow>();
            foreach (var row in Rows)
            {
                if (row.State == state) list.Add(row);
            }
            return list;
        }
    }
}
