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

        /// <summary>
        /// Serializes order-value allocation. The pull path calls NextSyncSeq on the UI
        /// thread and the refusal path reaches it through MarkRejected/MarkUnconfirmed on a
        /// thread-pool continuation, both on this one connection.
        /// </summary>
        private readonly object _seqLock = new object();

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
                    " PRIMARY KEY (kind, local_id));" +
                    // One durable counter for this till's own ordering. Two events on one
                    // machine - a pull request and a refusal, say - cannot be ordered by the
                    // wall clock, which steps backward, and a per-process reading does not
                    // survive a restart. This does both: it lives in the same file as the
                    // outbox and only ever goes up.
                    "CREATE TABLE IF NOT EXISTS sync_seq (" +
                    " id INTEGER PRIMARY KEY CHECK (id = 1)," +
                    " value INTEGER NOT NULL);" +
                    "INSERT OR IGNORE INTO sync_seq (id, value) VALUES (1, 0);";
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
            var have = new HashSet<string>(StringComparer.Ordinal);
            using (var cmd = Cmd())
            {
                cmd.CommandText = "PRAGMA table_info(outbox);";
                using (var r = cmd.ExecuteReader())
                    while (r.Read()) have.Add(Convert.ToString(r.GetValue(1)));
            }
            var sql = "";
            if (!have.Contains("rejected_at")) sql += "ALTER TABLE outbox ADD COLUMN rejected_at TEXT;";
            if (!have.Contains("rejected_reason")) sql += "ALTER TABLE outbox ADD COLUMN rejected_reason TEXT;";
            // The order value and the kind of answer. Rows written before these columns
            // existed keep NULL in both, which reads as "an answer whose order is unknown":
            // older than any pull request, never newer.
            if (!have.Contains("rejected_seq")) sql += "ALTER TABLE outbox ADD COLUMN rejected_seq INTEGER;";
            if (!have.Contains("rejected_kind")) sql += "ALTER TABLE outbox ADD COLUMN rejected_kind TEXT;";
            if (sql.Length == 0) return;
            using (var cmd = Cmd())
            {
                cmd.CommandText = sql;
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

        /// <summary>One queued op by id, or null when it is not waiting to be uploaded.</summary>
        public OutboxOp Get(string opId)
        {
            if (string.IsNullOrWhiteSpace(opId)) return null;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT op_id, type, payload, created_offline_at, attempts FROM outbox" +
                    " WHERE op_id = $id AND synced = 0;";
                cmd.Parameters.AddWithValue("$id", opId);
                using (var r = cmd.ExecuteReader())
                {
                    if (!r.Read()) return null;
                    return new OutboxOp(r.GetString(1), r.GetString(2))
                    {
                        OpId = r.GetString(0),
                        CreatedOfflineAt = DateTimeOffset.Parse(r.GetString(3)),
                        Attempts = r.GetInt32(4),
                    };
                }
            }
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
        /// The next value of this till's durable order counter. A pull request takes one
        /// before it goes out and a refusal takes one when it is recorded, so "was this
        /// refusal recorded after that request?" is a comparison of integers. The wall
        /// clock cannot reorder them and a restart cannot reset them.
        /// </summary>
        public long NextSyncSeq()
        {
            // ONE statement that increments and returns the new value, under the lock. Read
            // then write in two calls let two callers share a value - one increments, the
            // other increments and reads, the first then reads the same number - and two
            // events sharing a value is exactly the order this counter exists to keep.
            lock (_seqLock)
            {
                using (var cmd = Cmd())
                {
                    cmd.CommandText = "UPDATE sync_seq SET value = value + 1 WHERE id = 1 RETURNING value;";
                    return Convert.ToInt64(cmd.ExecuteScalar());
                }
            }
        }

        /// <summary>
        /// The order value of the last close this till queued that the server answered for
        /// good, or null when none has been. A refusal recorded after a pull was requested
        /// carries a higher value than that request, so the pull's word about the shift is
        /// the older fact. Rows written before the counter existed carry no value and are
        /// treated as older than any request.
        /// </summary>
        public long? LastRejectedCloseSeq()
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    // COALESCE, not plain MAX: a close refused before this column existed
                    // carries NULL, and a NULL-only set would make this return null - which
                    // reads as "no refusal" and lets a caller with no order value (zero)
                    // adopt the shift. Legacy refusals count as zero, so zero stays blocked
                    // and any real request (which is at least 1) keeps its behaviour.
                    "SELECT MAX(COALESCE(rejected_seq, 0)) FROM outbox WHERE type = 'rpc:daily_close'" +
                    " AND rejected_at IS NOT NULL;";
                var v = cmd.ExecuteScalar();
                if (v == null || v == DBNull.Value) return null;
                return Convert.ToInt64(v);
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
            Mark(opId, reason, whenUtc, PushRejection.KindRefused);
        }

        /// <summary>
        /// The server answered for good, but its answer cannot say whether the write landed:
        /// a close that comes back SHIFT_NOT_OPEN is exactly what a close the server already
        /// applied looks like once its reply is lost. The op still leaves the retry queue -
        /// the server repeats that answer - but it is recorded as unconfirmed rather than
        /// refused, and the till asks the owner to check the shift log instead of telling him
        /// the close failed.
        /// </summary>
        public void MarkUnconfirmed(string opId, string reason, DateTimeOffset whenUtc)
        {
            Mark(opId, reason, whenUtc, PushRejection.KindUnconfirmed);
        }

        private void Mark(string opId, string reason, DateTimeOffset whenUtc, string kind)
        {
            var seq = NextSyncSeq();
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "UPDATE outbox SET rejected_at = $t, rejected_reason = $r, rejected_seq = $q," +
                    " rejected_kind = $k WHERE op_id = $id AND synced = 0;";
                cmd.Parameters.AddWithValue("$t", whenUtc.UtcDateTime.ToString("o"));
                cmd.Parameters.AddWithValue("$r", reason ?? "UNKNOWN");
                cmd.Parameters.AddWithValue("$q", seq);
                cmd.Parameters.AddWithValue("$k", kind);
                cmd.Parameters.AddWithValue("$id", opId);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>
        /// Put a refused op back in the queue, one operation at a time, for a cashier who
        /// has dealt with the cause and wants it tried again. Nothing else moves: the op
        /// keeps its id, so the server answers a replay as a duplicate rather than booking
        /// a second time.
        ///
        /// Only a refused op can be cleared. An unconfirmed one - a close answered
        /// SHIFT_NOT_OPEN - is not retryable: the server repeats that answer whether the
        /// close landed or not, so a resend would turn "I cannot tell whether this landed"
        /// into "try again".
        ///
        /// The reason stays on the row, so what the server said is not erased by trying
        /// again, but the op is no longer listed among refusals: it is back in the queue.
        /// Returns false when there was nothing to clear, which makes a second press a
        /// no-op instead of a second queue entry.
        /// </summary>
        public bool ClearRejection(string opId)
        {
            using (var cmd = Cmd())
            {
                // Rows written before rejected_kind existed carry NULL there. Matching only
                // 'refused' left them listed as refusals and impossible to resend - a legacy
                // row the cashier could see and could not act on.
                //
                // Which legacy shape may be resent is decided by the op type, not by the
                // column happening to be null: a SALE or SALE_VOID carries the server's
                // answer for that op, and that answer is the same on every attempt, so a
                // resend asks the same question again. A CLOSE answered SHIFT_NOT_OPEN is
                // not like that - it is also what a close that landed looks like once its
                // reply is lost - so a legacy close stays excluded. Requeueing it could close
                // a shift twice, or re-close one already closed.
                cmd.CommandText =
                    "UPDATE outbox SET rejected_at = NULL" +
                    " WHERE op_id = $id AND synced = 0 AND rejected_at IS NOT NULL" +
                    " AND (rejected_kind = $k" +
                    "      OR (rejected_kind IS NULL AND type <> $close));";
                cmd.Parameters.AddWithValue("$k", PushRejection.KindRefused);
                cmd.Parameters.AddWithValue("$close", ShiftAdoption.DailyCloseOpType);
                cmd.Parameters.AddWithValue("$id", opId);
                return cmd.ExecuteNonQuery() > 0;
            }
        }

        /// <summary>
        /// True when this row is a refusal the cashier may send again. Not an unconfirmed one:
        /// a close answered SHIFT_NOT_OPEN may have landed, and asking again cannot tell.
        /// A legacy row with no kind follows the same split as ClearRejection: a sale or a void
        /// may be resent, a close may not.
        /// </summary>
        public bool IsResendable(string opId)
        {
            if (string.IsNullOrWhiteSpace(opId)) return false;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT COUNT(*) FROM outbox" +
                    " WHERE op_id = $id AND synced = 0 AND rejected_at IS NOT NULL" +
                    "   AND (rejected_kind = $k" +
                    "        OR (rejected_kind IS NULL AND type <> $close));";
                cmd.Parameters.AddWithValue("$k", PushRejection.KindRefused);
                cmd.Parameters.AddWithValue("$close", ShiftAdoption.DailyCloseOpType);
                cmd.Parameters.AddWithValue("$id", opId);
                return Convert.ToInt32(cmd.ExecuteScalar()) > 0;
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
                    "SELECT op_id, type, rejected_reason, rejected_at, rejected_kind FROM outbox" +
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
                            Kind = r.IsDBNull(4) ? PushRejection.KindRefused : r.GetString(4),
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
        /// <summary>PushRejection.KindRefused or KindUnconfirmed. The answer left the queue
        /// either way; only a refusal is a statement that the write did not land.</summary>
        public string Kind;
    }
}
