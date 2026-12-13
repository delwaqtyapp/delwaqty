using System;
using System.Collections.Generic;
using System.IO;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Close;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Sales;
using Microsoft.Data.Sqlite;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// One SQLite file (pos.db) hosting every per-merchant local store over a
    /// single connection, so a sale commit — outbox op + sales journal — is
    /// ONE transaction (review #120). A void is equally atomic (void op +
    /// journal mark).
    ///
    /// Upgrade path: legacy installs had outbox.db / sales.db as separate
    /// files in the same directory; ImportLegacyDb copies their rows in once
    /// and renames the old file aside.
    /// </summary>
    public sealed class PosLocalDb : IDisposable
    {
        private readonly SqliteConnection _db;

        public readonly OutboxStore Outbox;
        public readonly LocalSalesLog Sales;
        /// <summary>Drawer movements that are not sales (return cash out, debt cash
        /// in), tagged by shift, for expected cash at close.</summary>
        public readonly CashMovementsLog CashMovements;
        /// <summary>Unacknowledged commission-less sales (698): the only copy
        /// once the server has pushed them, since it never re-reports them.</summary>
        public readonly CommissionMissingStore CommissionMissing;
        /// <summary>Where the last successful pull got to (857). The till polls every
        /// 15 seconds, so it must ask only for what changed since then.</summary>
        public readonly PullCursorStore PullCursor;
        /// <summary>The last pharmacy-license verdict a pull carried (1355):
        /// the medicine gate's offline memory, ageing out on its own.</summary>
        public readonly PharmacyLicenseStore PharmacyLicense;

        /// <summary>
        /// Non-null when a legacy import failed or its row counts did not add
        /// up (review #120 migration follow-up): the legacy file is kept in
        /// place, but the app must show a visible repair state and refuse
        /// selling and sync until support looks — silently proceeding with an
        /// empty pos.db would orphan queued sales.
        /// </summary>
        public string RepairState { get; private set; }

        /// <summary>Rows imported per legacy table (diagnostics/tests).</summary>
        public readonly Dictionary<string, int> ImportedCounts = new Dictionary<string, int>();

        public PosLocalDb(string path) : this(path, importLegacy: true) { }

        public PosLocalDb(string path, bool importLegacy)
        {
            _db = OutboxStore.Open(path);
            try
            {
                Outbox = new OutboxStore(_db, false);
                Sales = new LocalSalesLog(_db, false);
                CashMovements = new CashMovementsLog(_db, false);
                CommissionMissing = new CommissionMissingStore(_db);
                PullCursor = new PullCursorStore(_db);
                PharmacyLicense = new PharmacyLicenseStore(_db);
                if (importLegacy)
                {
                    var dir = Path.GetDirectoryName(path);
                    if (!string.IsNullOrEmpty(dir))
                    {
                        ImportLegacyDb(dir, "outbox.db", "outbox", "op_id");
                        ImportLegacyDb(dir, "sales.db", "local_sales", "op_id");
                    }
                }
            }
            catch
            {
                // Corrupt/unreadable db (e.g. fail-closed scope probe in
                // MerchantScope): release the handle or the file stays locked
                // on Windows and even support cannot move/delete it.
                _db.Dispose();
                throw;
            }
        }

        /// <summary>
        /// Run body inside one IMMEDIATE transaction across all stores.
        /// Rolls back on any exception, so a half-written sale is impossible.
        /// </summary>
        public void Tx(Action body)
        {
            using (var tx = _db.BeginTransaction())
            {
                Outbox.Tx = tx; Sales.Tx = tx; Outbox.PaymentMeta.Tx = tx; CommissionMissing.Tx = tx; CashMovements.Tx = tx;
                try
                {
                    body();
                    tx.Commit();
                }
                finally
                {
                    Outbox.Tx = null; Sales.Tx = null; Outbox.PaymentMeta.Tx = null; CommissionMissing.Tx = null; CashMovements.Tx = null;
                }
            }
        }

        /// <summary>
        /// One line sold beyond the local balance. Selling past the balance
        /// is NOT blocked: no owner decision says a shop may not sell what
        /// the till thinks is gone (the shelf is often right and the count
        /// wrong), so the sale records normally, the local balance goes
        /// negative — the truthful local number until the next pull
        /// overwrites it with the server's — and the cashier is warned
        /// explicitly by name (internal test 2026-12-11, defect 6).
        /// </summary>
        public sealed class OversoldLine
        {
            public string ProductId;
            public string Name;
            public decimal Requested;
            public decimal AvailableBefore;
        }

        /// <summary>
        /// The one way a sale lands locally (review #120): the outbox op and
        /// the sales journal row commit together — a crash cannot record one
        /// without the other.
        /// </summary>
        public void CommitSale(OutboxOp op, SaleBuilder sale, string localShiftId)
        {
            CommitSale(op, sale, localShiftId, null);
        }

        /// <summary>
        /// CommitSale plus the local stock decrement, in the SAME
        /// transaction (defect 6): the catalogue file is ATTACHed to this
        /// connection, so op + journal + stock land together or not at
        /// all. Before this, the shown balance never moved on a sale and
        /// only a later pull corrected it. Lines with no product id (quick
        /// lines), products absent from the catalogue, and untracked stock
        /// (NULL) are skipped — there is no local balance to move. Returns
        /// the lines sold past their local balance, for the explicit
        /// cashier warning; an empty list is the normal case.
        /// </summary>
        public List<OversoldLine> CommitSale(OutboxOp op, SaleBuilder sale,
            string localShiftId, string catalogDbPath)
        {
            var oversold = new List<OversoldLine>();
            var attached = false;
            try
            {
                if (!string.IsNullOrEmpty(catalogDbPath))
                {
                    // ATTACH cannot run inside a transaction: attach first,
                    // then one transaction spans both files.
                    using (var cmd = _db.CreateCommand())
                    {
                        cmd.CommandText = "ATTACH DATABASE $p AS catalog;";
                        cmd.Parameters.AddWithValue("$p", catalogDbPath);
                        cmd.ExecuteNonQuery();
                    }
                    attached = true;
                }
                Tx(() =>
                {
                    // The op and journal inserts are INSERT OR IGNORE, so a
                    // retried commit of the same sale records nothing new;
                    // the stock decrement must be idempotent the same way,
                    // or a retry would take the goods off the shelf twice.
                    var alreadyRecorded = false;
                    using (var cmd = _db.CreateCommand())
                    {
                        cmd.Transaction = Outbox.Tx;
                        cmd.CommandText = "SELECT COUNT(*) FROM outbox WHERE op_id = $id;";
                        cmd.Parameters.AddWithValue("$id", op.OpId);
                        alreadyRecorded = Convert.ToInt64(cmd.ExecuteScalar()) > 0;
                    }
                    // Stock first, inside the transaction: if the op or the
                    // journal then fails, the decrement rolls back with it.
                    if (attached && !alreadyRecorded) DecrementLocalStock(sale, oversold);
                    Outbox.Enqueue(op);
                    Sales.Add(new LocalSalesLog.OutboxOpRef(op.OpId), sale, localShiftId);
                    // The reference and the picture ride after the sale (670): queued in the
                    // same transaction, uploaded on a later pass, never able to hold it back.
                    for (var i = 0; i < sale.Payments.Count; i++)
                    {
                        var p = sale.Payments[i];
                        Outbox.PaymentMeta.Save(op.OpId, i, p.Method, p.Amount, p.TransferRef, p.ProofFile);
                    }
                });
            }
            finally
            {
                if (attached)
                {
                    using (var cmd = _db.CreateCommand())
                    {
                        cmd.CommandText = "DETACH DATABASE catalog;";
                        cmd.ExecuteNonQuery();
                    }
                }
            }
            return oversold;
        }

        /// <summary>Move the local balance for every tracked product on the
        /// sale, aggregating duplicate lines of one product first so the
        /// oversell check sees the whole quantity leaving the shelf. When
        /// the row carries an import override that recorded a stock, the
        /// recorded stock moves to the post-sale balance in this same
        /// transaction: otherwise the next pull re-applies the imported
        /// stock and the goods sold return to the shelf silently, on every
        /// pull (code HOLD on #1850). A catalogue file from before the
        /// override column existed has no override to move, and the plain
        /// decrement it always got is still exactly right.</summary>
        private void DecrementLocalStock(SaleBuilder sale, List<OversoldLine> oversold)
        {
            var wanted = new Dictionary<string, decimal>();
            var names = new Dictionary<string, string>();
            foreach (var line in sale.Lines)
            {
                if (string.IsNullOrEmpty(line.ProductId)) continue;
                decimal soFar;
                wanted.TryGetValue(line.ProductId, out soFar);
                wanted[line.ProductId] = soFar + line.Qty;
                names[line.ProductId] = line.Name;
            }
            var hasOverrideColumn = CatalogHasImportOverrideColumn();
            foreach (var entry in wanted)
            {
                decimal? before = null;
                string importOverride = null;
                using (var cmd = _db.CreateCommand())
                {
                    cmd.Transaction = Outbox.Tx;
                    cmd.CommandText = hasOverrideColumn
                        ? "SELECT stock, import_override FROM catalog.products WHERE id = $id;"
                        : "SELECT stock FROM catalog.products WHERE id = $id;";
                    cmd.Parameters.AddWithValue("$id", entry.Key);
                    using (var r = cmd.ExecuteReader())
                    {
                        if (r.Read())
                        {
                            if (!r.IsDBNull(0)) before = Convert.ToDecimal(r.GetValue(0));
                            if (hasOverrideColumn && !r.IsDBNull(1))
                                importOverride = r.GetString(1);
                        }
                    }
                }
                if (!before.HasValue) continue; // absent or untracked: no balance to move
                if (entry.Value > before.Value)
                    oversold.Add(new OversoldLine
                    {
                        ProductId = entry.Key,
                        Name = names[entry.Key],
                        Requested = entry.Value,
                        AvailableBefore = before.Value,
                    });
                var after = before.Value - entry.Value;
                var movedOverride = ImportOverride.WithStockAfterSale(importOverride, after);
                using (var cmd = _db.CreateCommand())
                {
                    cmd.Transaction = Outbox.Tx;
                    if (movedOverride != null &&
                        !string.Equals(movedOverride, importOverride, StringComparison.Ordinal))
                    {
                        cmd.CommandText =
                            "UPDATE catalog.products SET stock = stock - $qty, " +
                            "import_override = $imp " +
                            "WHERE id = $id AND stock IS NOT NULL;";
                        cmd.Parameters.AddWithValue("$imp", movedOverride);
                    }
                    else
                    {
                        cmd.CommandText =
                            "UPDATE catalog.products SET stock = stock - $qty " +
                            "WHERE id = $id AND stock IS NOT NULL;";
                    }
                    cmd.Parameters.AddWithValue("$qty", Convert.ToDouble(entry.Value));
                    cmd.Parameters.AddWithValue("$id", entry.Key);
                    cmd.ExecuteNonQuery();
                }
            }
        }

        /// <summary>True when the ATTACHed catalogue already carries the
        /// import_override column. A till whose catalogue file predates it
        /// (and has not opened the catalogue since the upgrade added the
        /// column on open) must still sell: no column, no override, plain
        /// decrement.</summary>
        private bool CatalogHasImportOverrideColumn()
        {
            using (var cmd = _db.CreateCommand())
            {
                cmd.Transaction = Outbox.Tx;
                cmd.CommandText = "PRAGMA catalog.table_info(products);";
                using (var r = cmd.ExecuteReader())
                    while (r.Read())
                        if (string.Equals(r.GetString(1), "import_override",
                                StringComparison.OrdinalIgnoreCase))
                            return true;
            }
            return false;
        }

        /// <summary>
        /// Atomic void: void op enqueued and journal marked — all or nothing.
        /// </summary>
        public void VoidSale(OutboxOp voidOp, string saleOpId)
        {
            Tx(() =>
            {
                Outbox.Enqueue(voidOp);
                Sales.MarkVoided(saleOpId);
            });
        }

        /// <summary>
        /// Copy rows from a legacy single-table db file in the same directory
        /// into pos.db, then rename the file to &lt;name&gt;.migrated. Idempotent
        /// (INSERT OR IGNORE); a missing or empty legacy file is skipped.
        /// </summary>
        private void ImportLegacyDb(string dir, string fileName, string table, string pk)
        {
            var legacy = Path.Combine(dir, fileName);
            if (!File.Exists(legacy)) return;
            try
            {
                using (var attach = _db.CreateCommand())
                {
                    attach.CommandText = "ATTACH DATABASE $p AS legacy;";
                    attach.Parameters.AddWithValue("$p", legacy);
                    attach.ExecuteNonQuery();
                }
                try
                {
                    var cols = LegacyColumns(table);
                    // Assert the counts (review #120 migration follow-up):
                    // every legacy row must land in main unless its key is
                    // already there (idempotent re-import).
                    long legacyCount, alreadyThere, before, after;
                    using (var cmd = _db.CreateCommand())
                    {
                        cmd.CommandText = "SELECT COUNT(*) FROM legacy." + table + ";";
                        legacyCount = (long)cmd.ExecuteScalar();
                    }
                    using (var cmd = _db.CreateCommand())
                    {
                        cmd.CommandText = "SELECT COUNT(*) FROM legacy." + table +
                            " WHERE " + pk + " IN (SELECT " + pk + " FROM main." + table + ");";
                        alreadyThere = (long)cmd.ExecuteScalar();
                    }
                    using (var cmd = _db.CreateCommand())
                    {
                        cmd.CommandText = "SELECT COUNT(*) FROM main." + table + ";";
                        before = (long)cmd.ExecuteScalar();
                    }
                    using (var cmd = _db.CreateCommand())
                    {
                        cmd.CommandText = "INSERT OR IGNORE INTO main." + table +
                            " (" + cols + ") SELECT " + cols + " FROM legacy." + table + ";";
                        cmd.ExecuteNonQuery();
                    }
                    using (var cmd = _db.CreateCommand())
                    {
                        cmd.CommandText = "SELECT COUNT(*) FROM main." + table + ";";
                        after = (long)cmd.ExecuteScalar();
                    }
                    var inserted = after - before;
                    ImportedCounts[table] = (int)inserted;
                    if (inserted + alreadyThere != legacyCount)
                    {
                        RepairState = "legacy import of " + fileName + " lost rows (" +
                            legacyCount + " legacy, " + alreadyThere + " existing, " + inserted + " inserted)";
                        return; // keep the legacy file in place
                    }
                }
                finally
                {
                    using (var detach = _db.CreateCommand())
                    {
                        detach.CommandText = "DETACH DATABASE legacy;";
                        detach.ExecuteNonQuery();
                    }
                }
                File.Move(legacy, legacy + ".migrated");
            }
            catch (Exception ex)
            {
                // The file stays in place and the app must surface a repair
                // state instead of running on a silently empty pos.db.
                RepairState = "legacy import of " + fileName + " failed: " + ex.Message;
            }
        }

        private static string LegacyColumns(string table)
        {
            switch (table)
            {
                case "outbox":
                    return "op_id, type, payload, created_offline_at, attempts, synced";
                case "local_sales":
                    return "op_id, shift_id, total, payments, customer_id, customer_name, status, created_at";
                default:
                    throw new ArgumentException(table);
            }
        }

        public void Dispose() { _db.Dispose(); }
    }
}
