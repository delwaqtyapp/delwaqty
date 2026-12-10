using System;
using System.Collections.Generic;
using System.Globalization;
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
            public DateTimeOffset CreatedAt;
            public string InvoiceNo;      // the shop's daily number, printed on the receipt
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
                    " created_at TEXT NOT NULL);" +
                    "CREATE INDEX IF NOT EXISTS local_sales_shift ON local_sales(shift_id);";
                cmd.ExecuteNonQuery();
            }
            // Installs that predate the invoice number get the column here. SQLite has
            // no ADD COLUMN IF NOT EXISTS, so the table is asked first.
            if (!HasInvoiceColumn())
            {
                using (var cmd = Cmd())
                {
                    cmd.CommandText = "ALTER TABLE local_sales ADD COLUMN invoice_no TEXT;";
                    cmd.ExecuteNonQuery();
                }
            }
        }

        private bool HasInvoiceColumn()
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "PRAGMA table_info(local_sales);";
                using (var r = cmd.ExecuteReader())
                {
                    while (r.Read())
                        if (!r.IsDBNull(1) && r.GetString(1) == "invoice_no") return true;
                }
            }
            return false;
        }

        /// <summary>
        /// The next number for the shop's day, as yyyyMMdd-NNN. Taken from the highest
        /// number already in the journal for that local day, so a restart or a deleted
        /// row never reuses one. Call it inside the sale's transaction (CommitSale does).
        /// </summary>
        public string NextInvoiceNo(DateTimeOffset when)
        {
            // Invariant, always Gregorian. A device whose default calendar is not
            // Gregorian (ar-SA runs Umm al-Qura) would otherwise prefix the day with
            // a Hijri year - 1448 where the shop expects 2026 - and a device whose
            // culture changes would restart the day's count at 001.
            var day = when.ToLocalTime().ToString("yyyyMMdd", CultureInfo.InvariantCulture);
            var prefix = day + "-";
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT COALESCE(MAX(CAST(substr(invoice_no, 10) AS INTEGER)), 0)" +
                    " FROM local_sales WHERE invoice_no LIKE $p;";
                cmd.Parameters.AddWithValue("$p", prefix + "%");
                var last = 0;
                var v = cmd.ExecuteScalar();
                if (v != null && v != DBNull.Value) last = Convert.ToInt32(v);
                return prefix + (last + 1).ToString("000", CultureInfo.InvariantCulture);
            }
        }

        /// <summary>
        /// The invoice number already journalled for this op id, or null. A commit
        /// that runs twice (a retry after a lost reply, a replayed queue item) must
        /// hand back the number the sale was actually stored with: allocating a fresh
        /// one would print a number the journal does not hold and leave the next sale
        /// to receive the same one again.
        /// </summary>
        public string StoredInvoiceNo(string opId)
        {
            if (string.IsNullOrWhiteSpace(opId)) return null;
            using (var cmd = Cmd())
            {
                cmd.CommandText = "SELECT invoice_no FROM local_sales WHERE op_id = $id LIMIT 1;";
                cmd.Parameters.AddWithValue("$id", opId);
                var v = cmd.ExecuteScalar();
                return v == null || v == DBNull.Value ? null : Convert.ToString(v, CultureInfo.InvariantCulture);
            }
        }

        public void Add(OutboxOpRef op, SaleBuilder sale) { Add(op, sale, sale.ShiftId, sale.InvoiceNo); }

        /// <summary>Add with an explicit local shift grouping id (the sale payload
        /// may carry the SERVER shift id while the local journal groups by the
        /// locally-known id until the server id is adopted).</summary>
        public void Add(OutboxOpRef op, SaleBuilder sale, string shiftId) { Add(op, sale, shiftId, sale.InvoiceNo); }

        /// <summary>Add with the number the commit transaction allocated.</summary>
        public void Add(OutboxOpRef op, SaleBuilder sale, string shiftId, string invoiceNo)
        {
            // Payment exposes fields, not properties: IncludeFields is required.
            var payments = JsonSerializer.Serialize(sale.Payments, FieldJson);
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "INSERT OR IGNORE INTO local_sales" +
                    " (op_id, shift_id, total, payments, customer_id, customer_name, status, created_at, invoice_no)" +
                    " VALUES ($id, $shift, $total, $pay, $cid, $cname, 'completed', $at, $inv);";
                cmd.Parameters.AddWithValue("$id", op.OpId);
                cmd.Parameters.AddWithValue("$shift", (object)shiftId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$total", sale.Total);
                cmd.Parameters.AddWithValue("$pay", payments);
                cmd.Parameters.AddWithValue("$cid", (object)sale.CustomerId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$cname", (object)sale.CustomerName ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$at", DateTimeOffset.UtcNow.ToString("o"));
                cmd.Parameters.AddWithValue("$inv", (object)invoiceNo ?? DBNull.Value);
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
                    "SELECT op_id, shift_id, total, payments, customer_id, customer_name, status, created_at, invoice_no" +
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
                    "SELECT op_id, shift_id, total, payments, customer_id, customer_name, status, created_at, invoice_no" +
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
                InvoiceNo = r.IsDBNull(8) ? null : r.GetString(8),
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
