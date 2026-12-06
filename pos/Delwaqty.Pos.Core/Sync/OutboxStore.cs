using System;
using System.Collections.Generic;
using Microsoft.Data.Sqlite;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// SQLite-backed outbox. Survives crashes; push is idempotent server-side.
    /// Can share one connection with the other local stores (PosLocalDb) so a
    /// sale commit is a single transaction (review #120): when Tx is set the
    /// store's commands enlist in it.
    /// </summary>
    public sealed class OutboxStore : IDisposable
    {
        private readonly SqliteConnection _db;
        private readonly bool _ownsConnection;
        internal SqliteTransaction Tx;

        /// <summary>Transfer references and pictures waiting to reach the server (670).</summary>
        public readonly PaymentMetaStore PaymentMeta;

        public OutboxStore(string path) : this(Open(path), true) { }

        internal OutboxStore(SqliteConnection db, bool ownsConnection)
        {
            _db = db;
            _ownsConnection = ownsConnection;
            try
            {
                EnsureSchema();
                PaymentMeta = new PaymentMetaStore(_db);
            }
            catch
            {
                // A corrupt/unreadable db throws here; release the handle we
                // just opened or it stays locked on Windows (leaked connection).
                if (_ownsConnection) _db.Dispose();
                throw;
            }
        }

        internal static SqliteConnection Open(string path)
        {
            var cs = new SqliteConnectionStringBuilder { DataSource = path, Pooling = false }.ToString();
            // Pooling disabled: a pooled handle keeps the .db file locked after
            // Dispose on Windows, breaking migrations (File.Move), teardown and any
            // second opener. Stores here are long-lived, so pooling buys nothing.
            var db = new SqliteConnection(cs);
            db.Open();
            return db;
        }

        internal SqliteCommand Cmd()
        {
            var cmd = _db.CreateCommand();
            if (Tx != null) cmd.Transaction = Tx;
            return cmd;
        }

        private void EnsureSchema()
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "CREATE TABLE IF NOT EXISTS outbox (" +
                    " op_id TEXT PRIMARY KEY," +
                    " type TEXT NOT NULL," +
                    " payload TEXT NOT NULL," +
                    " created_offline_at TEXT NOT NULL," +
                    " attempts INTEGER NOT NULL DEFAULT 0," +
                    " synced INTEGER NOT NULL DEFAULT 0," +
                    " rejected_at TEXT," +
                    " rejected_reason TEXT);" +
                    "CREATE TABLE IF NOT EXISTS id_map (" +
                    " kind TEXT NOT NULL," +
                    " local_id TEXT NOT NULL," +
                    " server_id TEXT NOT NULL," +
                    " PRIMARY KEY (kind, local_id));";
                cmd.ExecuteNonQuery();
            }
            EnsureRejectedColumns();
            EnsureRejectedGuard();
        }

        /// <summary>
        /// A refused op is never deleted, by this code or by any tidy-up written
        /// later (856). It is the only record that the shop tried to cancel a sale
        /// and the server would not let it, so it is exactly the row a "keep the
        /// last N ops" cleanup would remove first. SQLite enforces that here, at
        /// the data layer, where such a cleanup would have to go through.
        /// </summary>
        private void EnsureRejectedGuard()
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "CREATE TRIGGER IF NOT EXISTS outbox_keep_rejected BEFORE DELETE ON outbox" +
                    " WHEN OLD.rejected_at IS NOT NULL BEGIN" +
                    " SELECT RAISE(ABORT, 'a refused op is never deleted: it is the only record that the shop tried and could not');" +
                    " END;";
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>
        /// Installs created before 856 have an outbox table without the rejected
        /// columns, and SQLite has no ADD COLUMN IF NOT EXISTS. Check first, add
        /// once. A failure here is survivable: a missing column only means a
        /// refused op keeps retrying as it did before, never that a write is lost.
        /// </summary>
        private void EnsureRejectedColumns()
        {
            var have = false;
            using (var cmd = Cmd())
            {
                cmd.CommandText = "PRAGMA table_info(outbox);";
                using (var r = cmd.ExecuteReader())
                    while (r.Read())
                        if (Convert.ToString(r.GetValue(1)) == "rejected_at") have = true;
            }
            if (have) return;
            using (var cmd = Cmd())
            {
                cmd.CommandText = "ALTER TABLE outbox ADD COLUMN rejected_at TEXT;" +
                                  "ALTER TABLE outbox ADD COLUMN rejected_reason TEXT;";
                cmd.ExecuteNonQuery();
            }
        }

        public void Enqueue(OutboxOp op)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "INSERT OR IGNORE INTO outbox (op_id, type, payload, created_offline_at, attempts, synced)" +
                    " VALUES ($id, $t, $p, $c, 0, 0);";
                cmd.Parameters.AddWithValue("$id", op.OpId);
                cmd.Parameters.AddWithValue("$t", op.Type);
                cmd.Parameters.AddWithValue("$p", op.PayloadJson);
                cmd.Parameters.AddWithValue("$c", op.CreatedOfflineAt.UtcDateTime.ToString("o"));
                cmd.ExecuteNonQuery();
            }
        }

        public List<OutboxOp> Pending(int limit)
        {
            var list = new List<OutboxOp>();
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT op_id, type, payload, created_offline_at, attempts FROM outbox" +
                    " WHERE synced = 0 AND rejected_at IS NULL ORDER BY created_offline_at, rowid LIMIT $lim;";
                cmd.Parameters.AddWithValue("$lim", limit);
                using (var r = cmd.ExecuteReader())
                {
                    while (r.Read())
                    {
                        list.Add(new OutboxOp(r.GetString(1), r.GetString(2))
                        {
                            OpId = r.GetString(0),
                            CreatedOfflineAt = DateTimeOffset.Parse(r.GetString(3)),
                            Attempts = r.GetInt32(4),
                        });
                    }
                }
            }
            return list;
        }

        /// <summary>
        /// True while the op is still waiting to be uploaded. A synced op can no
        /// longer be corrected, and UpdatePayload refuses to touch it.
        /// </summary>
        public bool IsPending(string opId)
        {
            if (string.IsNullOrWhiteSpace(opId)) return false;
            using (var cmd = Cmd())
            {
                cmd.CommandText = "SELECT COUNT(*) FROM outbox WHERE op_id = $id AND synced = 0;";
                cmd.Parameters.AddWithValue("$id", opId);
                return Convert.ToInt32(cmd.ExecuteScalar()) > 0;
            }
        }

        /// <summary>
        /// True when this device has ever queued a close for the shift, whether it is
        /// still waiting or already acknowledged. The server keeps reporting a shift as
        /// open until the close lands, so a pull response captured before the close can
        /// arrive after it and would otherwise re-adopt a shift the cashier has closed.
        /// A synced close is still a row here: synced rows are never deleted.
        ///
        /// The payload carries the LOCAL shift id until the shift_open op syncs and the
        /// sync engine swaps in the server id, so a close queued offline is matched
        /// through the id map as well.
        /// </summary>
        /// <summary>
        /// A shift opening this till queued that the server has not acknowledged yet.
        /// Until the push response is applied there is no local->server id for it, so
        /// nothing in the outbox can be matched against a server shift id - and the
        /// server's open shift may be this very shift, already closed locally.
        /// </summary>
        public bool HasPendingShiftOpen()
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT COUNT(*) FROM outbox WHERE type = 'shift_open'" +
                    " AND synced = 0 AND rejected_at IS NULL;";
                return Convert.ToInt32(cmd.ExecuteScalar()) > 0;
            }
        }

        /// <summary>
        /// When the last close this till queued was refused for good, or null when none
        /// has been. A refusal written after a pull was requested is newer than that pull
        /// response, so the response's word about the shift is the older fact.
        /// </summary>
        public DateTimeOffset? LastRejectedCloseAt()
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT MAX(rejected_at) FROM outbox WHERE type = 'rpc:daily_close'" +
                    " AND rejected_at IS NOT NULL;";
                var v = cmd.ExecuteScalar();
                if (v == null || v == DBNull.Value) return null;
                return DateTimeOffset.Parse(Convert.ToString(v),
                    System.Globalization.CultureInfo.InvariantCulture,
                    System.Globalization.DateTimeStyles.RoundtripKind);
            }
        }

        public bool HasCloseOpFor(string shiftId)
        {
            if (string.IsNullOrWhiteSpace(shiftId)) return false;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT COUNT(*) FROM outbox o" +
                    " WHERE o.type = $t" +
                    // A close the server refused for good never happened: the server's
                    // own word about that shift wins, so the till may adopt it back.
                    "   AND o.rejected_at IS NULL" +
                    "   AND (o.payload LIKE $p" +
                    "        OR EXISTS (SELECT 1 FROM id_map m" +
                    "                     WHERE m.kind = 'shift' AND m.server_id = $s" +
                    "                       AND o.payload LIKE '%' || m.local_id || '%'));";
                cmd.Parameters.AddWithValue("$t", ShiftAdoption.DailyCloseOpType);
                cmd.Parameters.AddWithValue("$p", "%" + shiftId + "%");
                cmd.Parameters.AddWithValue("$s", shiftId);
                return Convert.ToInt32(cmd.ExecuteScalar()) > 0;
            }
        }

        /// <summary>
        /// Rewrite a pending op's payload (review #117: the sync engine swaps a
        /// local shift id for the server id once the shift_open op synced).
        /// Synced rows are never touched.
        /// </summary>
        public void UpdatePayload(string opId, string newPayloadJson)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE outbox SET payload = $p WHERE op_id = $id AND synced = 0;";
                cmd.Parameters.AddWithValue("$p", newPayloadJson);
                cmd.Parameters.AddWithValue("$id", opId);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>The op's current payload, or null when the op is unknown.</summary>
        public string PayloadOf(string opId)
        {
            if (string.IsNullOrWhiteSpace(opId)) return null;
            using (var cmd = Cmd())
            {
                cmd.CommandText = "SELECT payload FROM outbox WHERE op_id = $id;";
                cmd.Parameters.AddWithValue("$id", opId);
                var v = cmd.ExecuteScalar();
                return v == null || v == DBNull.Value ? null : Convert.ToString(v);
            }
        }

        public void MarkSynced(string opId)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE outbox SET synced = 1 WHERE op_id = $id;";
                cmd.Parameters.AddWithValue("$id", opId);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>
        /// Put a prematurely-marked op back on the pending queue WITHOUT an
        /// attempt bump (review #117b: a duplicate shift_open whose result
        /// carried no server id stays queued until the server can resolve it
        /// by client_op_id — it is waiting, not failing).
        /// </summary>
        public void MarkUnsynced(string opId)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE outbox SET synced = 0 WHERE op_id = $id;";
                cmd.Parameters.AddWithValue("$id", opId);
                cmd.ExecuteNonQuery();
            }
        }

        public void BumpAttempts(string opId)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE outbox SET attempts = attempts + 1 WHERE op_id = $id;";
                cmd.Parameters.AddWithValue("$id", opId);
                cmd.ExecuteNonQuery();
            }
        }

        public int PendingCount()
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "SELECT count(*) FROM outbox WHERE synced = 0 AND rejected_at IS NULL;";
                return Convert.ToInt32(cmd.ExecuteScalar());
            }
        }

        /// <summary>
        /// Take a refused op out of the retry queue for good (856). The server's
        /// answer cannot change, so the op keeps that answer instead of being resent
        /// every minute. Nothing is deleted: the row stays for support and for the
        /// owner's screen.
        /// </summary>
        public void MarkRejected(string opId, string reason, DateTimeOffset whenUtc)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "UPDATE outbox SET rejected_at = $t, rejected_reason = $r WHERE op_id = $id AND synced = 0;";
                cmd.Parameters.AddWithValue("$t", whenUtc.UtcDateTime.ToString("o"));
                cmd.Parameters.AddWithValue("$r", reason ?? "UNKNOWN");
                cmd.Parameters.AddWithValue("$id", opId);
                cmd.ExecuteNonQuery();
            }
        }

        public int RejectedCount()
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "SELECT count(*) FROM outbox WHERE synced = 0 AND rejected_at IS NOT NULL;";
                return Convert.ToInt32(cmd.ExecuteScalar());
            }
        }

        /// <summary>The newest refused ops, so the till can say what they were.</summary>
        public List<RejectedOp> Rejected(int limit)
        {
            var list = new List<RejectedOp>();
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT op_id, type, rejected_reason, rejected_at FROM outbox" +
                    " WHERE synced = 0 AND rejected_at IS NOT NULL ORDER BY rejected_at DESC LIMIT $lim;";
                cmd.Parameters.AddWithValue("$lim", limit);
                using (var r = cmd.ExecuteReader())
                {
                    while (r.Read())
                    {
                        list.Add(new RejectedOp
                        {
                            OpId = r.GetString(0),
                            Type = r.GetString(1),
                            Reason = r.IsDBNull(2) ? null : r.GetString(2),
                            At = r.IsDBNull(3) ? (DateTimeOffset?)null : DateTimeOffset.Parse(r.GetString(3)),
                        });
                    }
                }
            }
            return list;
        }

        // ---- local->server id map (review #117 shift ids; also usable for
        // customers once the server resolves client ids) ----

        public void SetServerId(string kind, string localId, string serverId)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "INSERT INTO id_map (kind, local_id, server_id) VALUES ($k, $l, $s)" +
                    " ON CONFLICT (kind, local_id) DO UPDATE SET server_id = $s;";
                cmd.Parameters.AddWithValue("$k", kind);
                cmd.Parameters.AddWithValue("$l", localId);
                cmd.Parameters.AddWithValue("$s", serverId);
                cmd.ExecuteNonQuery();
            }
        }

        public string GetServerId(string kind, string localId)
        {
            if (localId == null) return null;
            using (var cmd = Cmd())
            {
                cmd.CommandText = "SELECT server_id FROM id_map WHERE kind = $k AND local_id = $l;";
                cmd.Parameters.AddWithValue("$k", kind);
                cmd.Parameters.AddWithValue("$l", localId);
                var v = cmd.ExecuteScalar();
                return v == null || v == DBNull.Value ? null : (string)v;
            }
        }

        public void Dispose() { if (_ownsConnection) _db.Dispose(); }
    }

    /// <summary>One op the server refused for good (856).</summary>
    public sealed class RejectedOp
    {
        public string OpId;
        public string Type;
        public string Reason;
        public DateTimeOffset? At;
    }
}
