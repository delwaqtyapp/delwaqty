using System;
using System.Collections.Generic;
using Microsoft.Data.Sqlite;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// The transfer reference and the customer's transfer picture for one payment, held
    /// until they reach the server (670). They travel after the sale, never with it: a
    /// picture that cannot upload must not hold a sale back, so the sale syncs first and
    /// this row is retried on every pass until the server takes it.
    ///
    /// Keyed by the sale's op id and the payment's place in that sale, so two payments of
    /// the same method and amount on one sale never merge into one row.
    /// </summary>
    public sealed class PaymentMetaStore
    {
        public sealed class Entry
        {
            public string OpId;
            public int Index;              // the payment's place in the sale
            public string Method;
            public decimal Amount;
            public string TransferRef;
            public string ProofLocal;      // this PC's file, deleted once uploaded
            public string ProofServer;     // the object path in cashier-payment-proofs
            public DateTimeOffset Created;
        }

        private readonly SqliteConnection _db;
        internal SqliteTransaction Tx;

        internal PaymentMetaStore(SqliteConnection db)
        {
            _db = db;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "CREATE TABLE IF NOT EXISTS payment_meta (" +
                    " op_id TEXT NOT NULL," +
                    " payment_index INTEGER NOT NULL," +
                    " method TEXT NOT NULL," +
                    " amount_piastres INTEGER NOT NULL," +
                    " transfer_ref TEXT," +
                    " proof_local TEXT," +
                    " proof_server TEXT," +
                    " done INTEGER NOT NULL DEFAULT 0," +
                    " failed INTEGER NOT NULL DEFAULT 0," +
                    " proof_failed INTEGER NOT NULL DEFAULT 0," +
                    " acknowledged INTEGER NOT NULL DEFAULT 0," +
                    " created_at TEXT NOT NULL," +
                    " PRIMARY KEY (op_id, payment_index));" +
                    "CREATE INDEX IF NOT EXISTS payment_meta_pending ON payment_meta(done);";
                cmd.ExecuteNonQuery();
            }
        }

        private SqliteCommand Cmd()
        {
            var cmd = _db.CreateCommand();
            if (Tx != null) cmd.Transaction = Tx;
            return cmd;
        }

        /// <summary>Remember what the cashier recorded. An empty pair is not stored at all.</summary>
        public void Save(string opId, int paymentIndex, string method, decimal amount,
                         string transferRef, string proofLocal)
        {
            if (string.IsNullOrEmpty(opId) || string.IsNullOrEmpty(method)) return;
            if (string.IsNullOrWhiteSpace(transferRef) && string.IsNullOrWhiteSpace(proofLocal)) return;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "INSERT INTO payment_meta(op_id, payment_index, method, amount_piastres, transfer_ref, proof_local, created_at)" +
                    " VALUES($op, $i, $m, $a, $ref, $proof, $at)" +
                    " ON CONFLICT(op_id, payment_index) DO UPDATE SET" +
                    "   transfer_ref = COALESCE(excluded.transfer_ref, transfer_ref)," +
                    "   proof_local = COALESCE(excluded.proof_local, proof_local);";
                cmd.Parameters.AddWithValue("$op", opId);
                cmd.Parameters.AddWithValue("$i", paymentIndex);
                cmd.Parameters.AddWithValue("$m", method);
                cmd.Parameters.AddWithValue("$a", Piastres(amount));
                cmd.Parameters.AddWithValue("$ref", string.IsNullOrWhiteSpace(transferRef)
                    ? (object)DBNull.Value : transferRef.Trim());
                cmd.Parameters.AddWithValue("$proof", (object)proofLocal ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$at", DateTimeOffset.UtcNow.ToString("O"));
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>The row for one payment of one sale, or null when nothing was
        /// ever recorded for it — a post-sale proof starts from here, so the
        /// dialog can show what is already on record instead of guessing.</summary>
        public Entry TryGet(string opId, int paymentIndex)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT op_id, payment_index, method, amount_piastres, transfer_ref, proof_local, proof_server, created_at" +
                    " FROM payment_meta WHERE op_id = $op AND payment_index = $i;";
                cmd.Parameters.AddWithValue("$op", opId ?? "");
                cmd.Parameters.AddWithValue("$i", paymentIndex);
                using (var r = cmd.ExecuteReader())
                    return r.Read() ? Read(r) : null;
            }
        }

        private static Entry Read(SqliteDataReader r)
        {
            return new Entry
            {
                OpId = r.GetString(0),
                Index = r.GetInt32(1),
                Method = r.GetString(2),
                Amount = r.GetInt64(3) / 100m,
                TransferRef = r.IsDBNull(4) ? null : r.GetString(4),
                ProofLocal = r.IsDBNull(5) ? null : r.GetString(5),
                ProofServer = r.IsDBNull(6) ? null : r.GetString(6),
                Created = DateTimeOffset.TryParse(r.GetString(7), out var c) ? c : DateTimeOffset.UtcNow,
            };
        }

        /// <summary>Rows still waiting for the server, oldest first.</summary>
        public List<Entry> Pending(int limit)
        {
            var list = new List<Entry>();
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT op_id, payment_index, method, amount_piastres, transfer_ref, proof_local, proof_server, created_at" +
                    " FROM payment_meta WHERE done = 0 AND failed = 0 ORDER BY created_at LIMIT $n;";
                cmd.Parameters.AddWithValue("$n", limit <= 0 ? 20 : limit);
                using (var r = cmd.ExecuteReader())
                {
                    while (r.Read())
                        list.Add(Read(r));
                }
            }
            return list;
        }

        /// <summary>
        /// The picture is on the server (or was already there from an attempt whose answer
        /// was lost), so a retry only has to make the call. Kept apart from MarkDone on
        /// purpose: a landed upload and a failed call must not re-upload next time.
        /// </summary>
        public void MarkUploaded(string opId, int paymentIndex, string proofServer)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "UPDATE payment_meta SET proof_server = COALESCE($path, proof_server), proof_local = NULL" +
                    " WHERE op_id = $op AND payment_index = $i;";
                cmd.Parameters.AddWithValue("$path", (object)proofServer ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$op", opId);
                cmd.Parameters.AddWithValue("$i", paymentIndex);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>The server has it: the row is done and the local copy can go.</summary>
        public void MarkDone(string opId, int paymentIndex, string proofServer)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "UPDATE payment_meta SET done = 1, proof_server = COALESCE($path, proof_server)" +
                    " WHERE op_id = $op AND payment_index = $i;";
                cmd.Parameters.AddWithValue("$path", (object)proofServer ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$op", opId);
                cmd.Parameters.AddWithValue("$i", paymentIndex);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>The picture can never be sent (file gone, too big): keep the reference, drop the picture.</summary>
        public void DropProof(string opId, int paymentIndex)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE payment_meta SET proof_local = NULL, proof_failed = 1 WHERE op_id = $op AND payment_index = $i;";
                cmd.Parameters.AddWithValue("$op", opId);
                cmd.Parameters.AddWithValue("$i", paymentIndex);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>
        /// The picture gave up (never accepted for too long): only the picture goes, the
        /// transfer reference stays queued until it syncs. Never drops a reference.
        /// </summary>
        public void GiveUpPicture(string opId, int paymentIndex)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE payment_meta SET proof_local = NULL, proof_server = NULL, proof_failed = 1" +
                                  " WHERE op_id = $op AND payment_index = $i;";
                cmd.Parameters.AddWithValue("$op", opId);
                cmd.Parameters.AddWithValue("$i", paymentIndex);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>The cashier saw the notice: those rows stop being counted. Nothing is deleted.</summary>
        public void AcknowledgeProofFailures()
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE payment_meta SET acknowledged = 1 WHERE (proof_failed = 1 OR failed = 1) AND acknowledged = 0;";
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>
        /// How many payments have a proof the till TRIED to send and could not (picture given
        /// up, or a row given up), not yet acknowledged. A sale that never had a reference or
        /// picture has no row at all, so it is never counted: proof is optional.
        /// </summary>
        public int UnuploadedProofCount()
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "SELECT COUNT(*) FROM payment_meta WHERE (proof_failed = 1 OR failed = 1) AND acknowledged = 0;";
                return Convert.ToInt32(cmd.ExecuteScalar());
            }
        }

        /// <summary>Give up on this row for good: it is no longer retried.</summary>
        public void MarkFailed(string opId, int paymentIndex)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE payment_meta SET failed = 1 WHERE op_id = $op AND payment_index = $i;";
                cmd.Parameters.AddWithValue("$op", opId);
                cmd.Parameters.AddWithValue("$i", paymentIndex);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>Rows that were given up on (for a support screen or a log).</summary>
        public int FailedCount()
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "SELECT COUNT(*) FROM payment_meta WHERE failed = 1;";
                return Convert.ToInt32(cmd.ExecuteScalar());
            }
        }

        /// <summary>Money is stored in piastres: an integer, never a float.</summary>
        private static long Piastres(decimal amount)
        {
            return (long)Math.Round(amount * 100m, MidpointRounding.AwayFromZero);
        }
    }
}
