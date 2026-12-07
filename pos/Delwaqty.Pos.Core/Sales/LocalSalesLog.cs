using System;
using System.Collections.Generic;
using System.Text.Json;
using Delwaqty.Pos.Core.Close;
using Microsoft.Data.Sqlite;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// Local record of sales made on this device. Feeds the offline
    /// daily-close estimate (DailyCloseCalculator), the void flow (a void
    /// needs the sale's op id, which is its idempotency key server-side),
    /// and receipt reprints. The server stays the source of truth; this is
    /// the device's own journal.
    /// </summary>
    public sealed class LocalSalesLog : IDisposable
    {
        public sealed class Entry
        {
            public string OpId;
            public string ShiftId;
            public decimal Total;
            public string PaymentsJson;
            public string CustomerId;
            public string CustomerName;
            public string Status;         // completed | voided
            /// <summary>
            /// The server booked this sale but this till never saw the figures it decided
            /// with. A replay (a duplicate answer to a push whose first answer was lost)
            /// carries only the sale id - not the server's total, not whether it repriced a
            /// line, not whether it could record the commission - so the till cannot claim
            /// the two agree. It is NOT a failure: the sale is on the server. It is the
            /// honest state of what this device knows, and a later replay that does carry
            /// the figures clears it.
            /// </summary>
            public bool FiguresUnconfirmed;
            public DateTimeOffset CreatedAt;
        }

        private readonly SqliteConnection _db;
        private readonly bool _ownsConnection;
        internal SqliteTransaction Tx;

        public LocalSalesLog(string path) : this(Sync.OutboxStore.Open(path), true) { }

        internal LocalSalesLog(SqliteConnection db, bool ownsConnection)
        {
            _db = db;
            _ownsConnection = ownsConnection;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "CREATE TABLE IF NOT EXISTS local_sales (" +
                    " op_id TEXT PRIMARY KEY," +
                    " shift_id TEXT," +
                    " total REAL NOT NULL," +
                    " payments TEXT NOT NULL DEFAULT '[]'," +
                    " customer_id TEXT," +
                    " customer_name TEXT," +
                    " status TEXT NOT NULL DEFAULT 'completed'," +
                    " created_at TEXT NOT NULL," +
                    " figures_unconfirmed INTEGER NOT NULL DEFAULT 0);" +
                    "CREATE INDEX IF NOT EXISTS local_sales_shift ON local_sales(shift_id);";
                cmd.ExecuteNonQuery();
            }
            EnsureFiguresColumn();
        }

        public void Add(OutboxOpRef op, SaleBuilder sale) { Add(op, sale, sale.ShiftId); }

        /// <summary>Add with an explicit local shift grouping id (the sale payload
        /// may carry the SERVER shift id while the local journal groups by the
        /// locally-known id until the server id is adopted).</summary>
        public void Add(OutboxOpRef op, SaleBuilder sale, string shiftId)
        {
            // Payment exposes fields, not properties: IncludeFields is required.
            var payments = JsonSerializer.Serialize(sale.Payments, FieldJson);
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "INSERT OR IGNORE INTO local_sales" +
                    " (op_id, shift_id, total, payments, customer_id, customer_name, status, created_at)" +
                    " VALUES ($id, $shift, $total, $pay, $cid, $cname, 'completed', $at);";
                cmd.Parameters.AddWithValue("$id", op.OpId);
                cmd.Parameters.AddWithValue("$shift", (object)shiftId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$total", sale.Total);
                cmd.Parameters.AddWithValue("$pay", payments);
                cmd.Parameters.AddWithValue("$cid", (object)sale.CustomerId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$cname", (object)sale.CustomerName ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$at", DateTimeOffset.UtcNow.ToString("o"));
                cmd.ExecuteNonQuery();
            }
        }

        private static readonly JsonSerializerOptions FieldJson =
            new JsonSerializerOptions { IncludeFields = true };

        /// <summary>Small indirection so the log does not depend on OutboxOp.</summary>
        public sealed class OutboxOpRef
        {
            public string OpId;
            public OutboxOpRef(string opId) { OpId = opId; }
        }

        /// <summary>Reassign all rows of one local shift id to another (adopting
        /// the server shift id after the shift_open op syncs).</summary>
        public void RemapShift(string oldShiftId, string newShiftId)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE local_sales SET shift_id = $new WHERE shift_id = $old;";
                cmd.Parameters.AddWithValue("$new", newShiftId);
                cmd.Parameters.AddWithValue("$old", oldShiftId);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>
        /// Installs the marker column on a database written before it existed. An install
        /// that already has the table keeps its rows; only the column is added.
        /// </summary>
        private void EnsureFiguresColumn()
        {
            var have = false;
            using (var cmd = Cmd())
            {
                cmd.CommandText = "PRAGMA table_info(local_sales);";
                using (var r = cmd.ExecuteReader())
                    while (r.Read())
                        if (string.Equals(r.GetString(1), "figures_unconfirmed", StringComparison.Ordinal)) have = true;
            }
            if (have) return;
            using (var cmd = Cmd())
            {
                cmd.CommandText = "ALTER TABLE local_sales ADD COLUMN figures_unconfirmed INTEGER NOT NULL DEFAULT 0;";
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>
        /// Mark, or clear, "the server booked this and this till never saw the figures it
        /// decided with". Clearing matters as much as setting: a replay that carries the
        /// figures is the answer this marker was waiting for, so it must not be ignored as
        /// "already booked".
        /// </summary>
        public void SetFiguresUnconfirmed(string opId, bool unconfirmed)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE local_sales SET figures_unconfirmed = $v WHERE op_id = $id;";
                cmd.Parameters.AddWithValue("$v", unconfirmed ? 1 : 0);
                cmd.Parameters.AddWithValue("$id", opId);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>The sale row for one op, or null when this device never logged it.</summary>
        public Entry Get(string opId)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT op_id, shift_id, total, payments, customer_id, customer_name, status," +
                    " created_at, figures_unconfirmed FROM local_sales WHERE op_id = $id;";
                cmd.Parameters.AddWithValue("$id", opId);
                using (var r = cmd.ExecuteReader())
                    return r.Read() ? Read(r) : null;
            }
        }

        public void MarkVoided(string opId)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE local_sales SET status = 'voided' WHERE op_id = $id;";
                cmd.Parameters.AddWithValue("$id", opId);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>
        /// Put a sale back to completed (856). The till marks a void locally the
        /// moment the cashier does it; when the server then refuses that void for
        /// good (the sale has a return), the screen must agree with the server
        /// instead of showing a sale as cancelled that the books still carry.
        /// </summary>
        public void MarkUnvoided(string opId)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE local_sales SET status = 'completed' WHERE op_id = $id;";
                cmd.Parameters.AddWithValue("$id", opId);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>Take the server-approved total for a sale: the server may
        /// have clamped the discount or repriced lines, and the journal must
        /// follow the server, not the till.</summary>
        public void UpdateTotal(string opId, decimal total)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE local_sales SET total = $t WHERE op_id = $id;";
                cmd.Parameters.AddWithValue("$t", total);
                cmd.Parameters.AddWithValue("$id", opId);
                cmd.ExecuteNonQuery();
            }
        }

        public List<Entry> SalesForShift(string shiftId)
        {
            var list = new List<Entry>();
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT op_id, shift_id, total, payments, customer_id, customer_name, status, created_at, figures_unconfirmed" +
                    " FROM local_sales WHERE shift_id = $s ORDER BY created_at;";
                cmd.Parameters.AddWithValue("$s", shiftId ?? "");
                using (var r = cmd.ExecuteReader()) while (r.Read()) list.Add(Read(r));
            }
            return list;
        }

        public List<Entry> Recent(int limit)
        {
            var list = new List<Entry>();
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT op_id, shift_id, total, payments, customer_id, customer_name, status, created_at, figures_unconfirmed" +
                    " FROM local_sales ORDER BY created_at DESC LIMIT $lim;";
                cmd.Parameters.AddWithValue("$lim", limit);
                using (var r = cmd.ExecuteReader()) while (r.Read()) list.Add(Read(r));
            }
            return list;
        }

        /// <summary>One payment of a recorded sale, in the order the till took it.</summary>
        public sealed class SalePayment
        {
            public int Index;
            public string Method;
            public decimal Amount;
            /// <summary>The transfer number recorded at sale time, if any.</summary>
            public string TransferRef;
            /// <summary>This PC's file with the transfer picture, recorded at sale time, if any.</summary>
            public string ProofFile;
        }

        /// <summary>The payments of one recorded sale, in the order the till took
        /// them (the index is the payment's place in the sale, which is also the
        /// key payment_meta uses). Empty when the sale is not in this journal:
        /// a post-sale proof can only attach to a sale this till recorded.</summary>
        public List<SalePayment> SalePayments(string opId)
        {
            var list = new List<SalePayment>();
            using (var cmd = Cmd())
            {
                cmd.CommandText = "SELECT payments FROM local_sales WHERE op_id = $id;";
                cmd.Parameters.AddWithValue("$id", opId ?? "");
                var json = cmd.ExecuteScalar() as string;
                if (string.IsNullOrEmpty(json)) return list;
                try
                {
                    using (var doc = JsonDocument.Parse(json))
                    {
                        var i = 0;
                        foreach (var p in doc.RootElement.EnumerateArray())
                        {
                            list.Add(new SalePayment
                            {
                                Index = i++,
                                Method = p.TryGetProperty("Method", out var m) ? m.GetString() : null,
                                Amount = p.TryGetProperty("Amount", out var a) ? a.GetDecimal() : 0m,
                                TransferRef = p.TryGetProperty("TransferRef", out var r) ? r.GetString() : null,
                                ProofFile = p.TryGetProperty("ProofFile", out var f) ? f.GetString() : null,
                            });
                        }
                    }
                }
                catch (JsonException) { }
                return list;
            }
        }

        /// <summary>Convert shift sales to the daily-close calculator's records.</summary>
        public List<DailyCloseCalculator.SaleRecord> CloseRecordsFor(string shiftId)
        {
            var records = new List<DailyCloseCalculator.SaleRecord>();
            foreach (var e in SalesForShift(shiftId))
            {
                var rec = new DailyCloseCalculator.SaleRecord
                {
                    Status = e.Status,
                    TotalAmount = e.Total,
                };
                using (var doc = JsonDocument.Parse(e.PaymentsJson))
                {
                    foreach (var p in doc.RootElement.EnumerateArray())
                    {
                        var method = p.TryGetProperty("Method", out var m) ? m.GetString() : null;
                        var amount = p.TryGetProperty("Amount", out var a) ? a.GetDecimal() : 0m;
                        if (method != null) rec.Payments.Add((method, amount));
                    }
                }
                records.Add(rec);
            }
            return records;
        }

        private static Entry Read(SqliteDataReader r)
        {
            return new Entry
            {
                OpId = r.GetString(0),
                ShiftId = r.IsDBNull(1) ? null : r.GetString(1),
                Total = Convert.ToDecimal(r.GetDouble(2)),
                PaymentsJson = r.GetString(3),
                CustomerId = r.IsDBNull(4) ? null : r.GetString(4),
                CustomerName = r.IsDBNull(5) ? null : r.GetString(5),
                Status = r.GetString(6),
                CreatedAt = DateTimeOffset.Parse(r.GetString(7)),
                FiguresUnconfirmed = r.FieldCount > 8 && !r.IsDBNull(8) && r.GetInt32(8) != 0,
            };
        }

        internal SqliteCommand Cmd()
        {
            var cmd = _db.CreateCommand();
            if (Tx != null) cmd.Transaction = Tx;
            return cmd;
        }

        public void Dispose() { if (_ownsConnection) _db.Dispose(); }
    }
}
