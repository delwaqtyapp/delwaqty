using System;
using System.Globalization;
using System.Text.Json;
using Microsoft.Data.Sqlite;

namespace Delwaqty.Pos.Core.Close
{
    /// <summary>
    /// This device's journal of drawer cash movements that are not sales: cash handed
    /// back for a return (server-confirmed, online only) and cash collected against a
    /// customer's debt. Expected cash at close needs both, and neither is in the local
    /// sales journal. Each row is tagged with the shift that was open when the money
    /// moved, so the figure works offline and per shift. Amounts are stored as
    /// invariant decimal text: money never rides a REAL column.
    ///
    /// A return row's amount is the server's refund_cash: positive out of the drawer,
    /// and an undone return records its own negative row, so the sum nets to zero -
    /// the same shape the server sums in cashier_daily_close. Debt rows are positive
    /// into the drawer and keyed by the debt_payment op id.
    /// </summary>
    public sealed class CashMovementsLog : IDisposable
    {
        public const string ReturnCash = "return_cash";
        public const string DebtCash = "debt_cash";

        public sealed class Totals
        {
            public decimal CashReturned;
            public decimal DebtCashCollected;
        }

        private readonly SqliteConnection _db;
        private readonly bool _ownsConnection;
        internal SqliteTransaction Tx;

        public CashMovementsLog(string path) : this(Sync.OutboxStore.Open(path), true) { }

        internal CashMovementsLog(SqliteConnection db, bool ownsConnection)
        {
            _db = db;
            _ownsConnection = ownsConnection;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "CREATE TABLE IF NOT EXISTS cash_movements (" +
                    " ref_id TEXT PRIMARY KEY," +
                    " shift_id TEXT," +
                    " kind TEXT NOT NULL," +
                    " amount TEXT NOT NULL," +
                    " created_at TEXT NOT NULL);" +
                    "CREATE INDEX IF NOT EXISTS cash_movements_shift ON cash_movements(shift_id);";
                cmd.ExecuteNonQuery();
            }
        }

        private SqliteCommand Cmd()
        {
            var cmd = _db.CreateCommand();
            if (Tx != null) cmd.Transaction = Tx;
            return cmd;
        }

        /// <summary>Record one movement. Idempotent by ref_id (the return id, or the
        /// debt_payment op id): recording the same movement twice counts it once.
        /// A movement with no open shift is kept untagged and counts for no shift -
        /// it sits in the drawer and belongs in the next shift's opening float.</summary>
        public void Record(string refId, string shiftId, string kind, decimal amount)
        {
            if (string.IsNullOrEmpty(refId) || kind == null) return;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "INSERT OR IGNORE INTO cash_movements (ref_id, shift_id, kind, amount, created_at)" +
                    " VALUES ($id, $shift, $kind, $amount, $at);";
                cmd.Parameters.AddWithValue("$id", refId);
                cmd.Parameters.AddWithValue("$shift", (object)shiftId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$kind", kind);
                cmd.Parameters.AddWithValue("$amount", amount.ToString(CultureInfo.InvariantCulture));
                cmd.Parameters.AddWithValue("$at", DateTimeOffset.UtcNow.ToString("o"));
                cmd.ExecuteNonQuery();
            }
        }

        public Totals TotalsForShift(string shiftId)
        {
            var totals = new Totals();
            if (string.IsNullOrEmpty(shiftId)) return totals;
            using (var cmd = Cmd())
            {
                cmd.CommandText = "SELECT kind, amount FROM cash_movements WHERE shift_id = $s;";
                cmd.Parameters.AddWithValue("$s", shiftId);
                using (var r = cmd.ExecuteReader())
                {
                    while (r.Read())
                    {
                        decimal amount;
                        if (!decimal.TryParse(r.GetString(1), NumberStyles.Number,
                                CultureInfo.InvariantCulture, out amount)) continue;
                        if (r.GetString(0) == ReturnCash) totals.CashReturned += amount;
                        else if (r.GetString(0) == DebtCash) totals.DebtCashCollected += amount;
                    }
                }
            }
            return totals;
        }

        /// <summary>Reassign one local shift id to another, like the sales journal,
        /// when the server shift id is adopted after shift_open syncs.</summary>
        public void RemapShift(string oldShiftId, string newShiftId)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE cash_movements SET shift_id = $new WHERE shift_id = $old;";
                cmd.Parameters.AddWithValue("$new", newShiftId);
                cmd.Parameters.AddWithValue("$old", oldShiftId);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>
        /// Debt collected before this journal existed is still in the outbox: synced
        /// debt_payment rows are never deleted and carry the amount. Backfill the
        /// current shift's collections from them, bounded below by this shift's
        /// shift_open op, keyed by op id so a collection the journal already holds
        /// is never counted twice. Returns false when this device never queued the
        /// shift_open (a shift adopted from the server), so the caller can say the
        /// pre-journal part is unknown instead of treating it as zero.
        /// A refused debt_payment still counts: the cash was taken into the drawer
        /// whatever the server later said about the debt.
        /// </summary>
        public bool BackfillDebtFromOutbox(string shiftId)
        {
            if (string.IsNullOrEmpty(shiftId)) return false;
            string openedAt = null;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT created_offline_at FROM outbox WHERE type = 'shift_open'" +
                    " AND (op_id = $s OR op_id IN (SELECT local_id FROM id_map" +
                    "       WHERE kind = 'shift' AND server_id = $s))" +
                    " ORDER BY created_offline_at LIMIT 1;";
                cmd.Parameters.AddWithValue("$s", shiftId);
                var v = cmd.ExecuteScalar();
                if (v != null && v != DBNull.Value) openedAt = (string)v;
            }
            if (openedAt == null) return false;

            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT op_id, payload FROM outbox WHERE type = 'debt_payment'" +
                    " AND created_offline_at >= $from ORDER BY created_offline_at, rowid;";
                cmd.Parameters.AddWithValue("$from", openedAt);
                var rows = new System.Collections.Generic.List<string[]>();
                using (var r = cmd.ExecuteReader())
                    while (r.Read()) rows.Add(new[] { r.GetString(0), r.GetString(1) });
                foreach (var row in rows)
                {
                    decimal amount;
                    if (TryDebtAmount(row[1], out amount) && amount > 0m)
                        Record(row[0], shiftId, DebtCash, amount);
                }
            }
            return true;
        }

        private static bool TryDebtAmount(string payloadJson, out decimal amount)
        {
            amount = 0m;
            try
            {
                using (var doc = JsonDocument.Parse(payloadJson ?? "{}"))
                {
                    JsonElement el;
                    if (!doc.RootElement.TryGetProperty("amount", out el)) return false;
                    if (el.ValueKind == JsonValueKind.Number) return el.TryGetDecimal(out amount);
                    if (el.ValueKind == JsonValueKind.String)
                        return decimal.TryParse(el.GetString(), NumberStyles.Number,
                            CultureInfo.InvariantCulture, out amount);
                    return false;
                }
            }
            catch (JsonException) { return false; }
        }

        public void Dispose() { if (_ownsConnection) _db.Dispose(); }
    }
}
