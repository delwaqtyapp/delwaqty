using System;
using System.Collections.Generic;
using Microsoft.Data.Sqlite;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// Unacknowledged sales the server synced WITHOUT recording a commission
    /// (no active rule, 631), kept until the cashier acknowledges them (698).
    ///
    /// The server NEVER re-reports an already-pushed sale: v_missing is built
    /// per call from the current batch only (631). So an in-memory list loses
    /// the alert permanently on app restart — this table is the only copy.
    /// Same pattern as the 670 proof alert in PaymentMetaStore: a SQLite
    /// table in pos.db, created on first use, cleared only on acknowledgement.
    ///
    /// Keyed by the server sale id; the local op id rides along when the
    /// sale's own push result carried the flag, so the till can point at the
    /// invoice in the journal (whose "المرجع" column shows the local op id).
    /// A top-level-only entry (older server answer) has no local id.
    /// </summary>
    public sealed class CommissionMissingStore
    {
        public sealed class Entry
        {
            public string SaleId;
            public string OpId;
            public DateTimeOffset Created;
        }

        private readonly SqliteConnection _db;
        internal SqliteTransaction Tx;

        internal CommissionMissingStore(SqliteConnection db)
        {
            _db = db;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "CREATE TABLE IF NOT EXISTS commission_missing (" +
                    " sale_id TEXT PRIMARY KEY," +
                    " op_id TEXT," +
                    " created_at TEXT NOT NULL);";
                cmd.ExecuteNonQuery();
            }
        }

        private SqliteCommand Cmd()
        {
            var cmd = _db.CreateCommand();
            if (Tx != null) cmd.Transaction = Tx;
            return cmd;
        }

        /// <summary>Remember one sale, once. A later call that knows the local
        /// op id fills it in when it was recorded without one; an unknown op
        /// id never overwrites a known one.</summary>
        public void Record(string saleId, string opId)
        {
            if (string.IsNullOrEmpty(saleId)) return;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "INSERT INTO commission_missing(sale_id, op_id, created_at)" +
                    " VALUES($sale, $op, $at)" +
                    " ON CONFLICT(sale_id) DO UPDATE SET" +
                    "   op_id = COALESCE(commission_missing.op_id, excluded.op_id);";
                cmd.Parameters.AddWithValue("$sale", saleId);
                cmd.Parameters.AddWithValue("$op", (object)opId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$at", DateTimeOffset.UtcNow.ToString("O"));
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>Unacknowledged sales, oldest first.</summary>
        public List<Entry> All()
        {
            var list = new List<Entry>();
            using (var cmd = Cmd())
            {
                cmd.CommandText = "SELECT sale_id, op_id, created_at FROM commission_missing ORDER BY created_at;";
                using (var r = cmd.ExecuteReader())
                {
                    while (r.Read())
                        list.Add(new Entry
                        {
                            SaleId = r.GetString(0),
                            OpId = r.IsDBNull(1) ? null : r.GetString(1),
                            Created = DateTimeOffset.TryParse(r.GetString(2), out var c) ? c : DateTimeOffset.UtcNow,
                        });
                }
            }
            return list;
        }

        /// <summary>The cashier acknowledged the alert: every held sale goes. The only clear site.</summary>
        public void Clear()
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "DELETE FROM commission_missing;";
                cmd.ExecuteNonQuery();
            }
        }
    }
}
