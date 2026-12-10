using System;
using System.Collections.Generic;
using System.IO;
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
        /// <summary>Unacknowledged commission-less sales (698): the only copy
        /// once the server has pushed them, since it never re-reports them.</summary>
        public readonly CommissionMissingStore CommissionMissing;
        /// <summary>Where the last successful pull got to (857). The till polls every
        /// 15 seconds, so it must ask only for what changed since then.</summary>
        public readonly PullCursorStore PullCursor;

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
                CommissionMissing = new CommissionMissingStore(_db);
                PullCursor = new PullCursorStore(_db);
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
                Outbox.Tx = tx; Sales.Tx = tx; Outbox.PaymentMeta.Tx = tx; CommissionMissing.Tx = tx;
                try
                {
                    body();
                    tx.Commit();
                }
                finally
                {
                    Outbox.Tx = null; Sales.Tx = null; Outbox.PaymentMeta.Tx = null; CommissionMissing.Tx = null;
                }
            }
        }

        /// <summary>
        /// The one way a sale lands locally (review #120): the outbox op and
        /// the sales journal row commit together — a crash cannot record one
        /// without the other.
        /// </summary>
        public void CommitSale(OutboxOp op, SaleBuilder sale, string localShiftId)
        {
            string invoiceNo = null;
            Tx(() =>
            {
                Outbox.Enqueue(op);
                // The shop's daily invoice number is allocated here, inside the same
                // transaction as the row it belongs to, so two sales can never print
                // the same number and a crash cannot leave a gap that is reused.
                //
                // A replay keeps the number the sale was stored with. The journal
                // insert is INSERT OR IGNORE, so a second commit of the same op is a
                // no-op - but allocating first would return a number the journal does
                // not hold, print it, and leave the next sale to receive it again.
                invoiceNo = Sales.StoredInvoiceNo(op.OpId) ?? Sales.NextInvoiceNo(DateTimeOffset.Now);
                Sales.Add(new LocalSalesLog.OutboxOpRef(op.OpId), sale, localShiftId, invoiceNo);
                // The reference and the picture ride after the sale (670): queued in the
                // same transaction, uploaded on a later pass, never able to hold it back.
                for (var i = 0; i < sale.Payments.Count; i++)
                {
                    var p = sale.Payments[i];
                    Outbox.PaymentMeta.Save(op.OpId, i, p.Method, p.Amount, p.TransferRef, p.ProofFile);
                }
            });
            // Only a committed sale carries a number. If the transaction above threw,
            // the caller gets an unnumbered sale rather than one that looks printed.
            sale.InvoiceNo = invoiceNo;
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
