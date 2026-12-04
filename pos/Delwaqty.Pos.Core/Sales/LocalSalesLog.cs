using System;
using System.Collections.Generic;
using System.Linq;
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
            public string LinesJson;      // sale lines (R4-C05); '[]' for rows written before it
            public decimal Discount;      // sale discount (R4-C05); 0 for rows written before it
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
                    " lines TEXT NOT NULL DEFAULT '[]'," +
                    " discount REAL NOT NULL DEFAULT 0," +
                    " created_at TEXT NOT NULL);" +
                    "CREATE INDEX IF NOT EXISTS local_sales_shift ON local_sales(shift_id);";
                cmd.ExecuteNonQuery();
            }
            // Tills that wrote rows before R4-C05 have no lines/discount
            // columns: add them in place so their journals keep reading
            // (reprint refuses those rows — they carry no lines to print).
            EnsureColumn("lines", "TEXT NOT NULL DEFAULT '[]'");
            EnsureColumn("discount", "REAL NOT NULL DEFAULT 0");
        }

        private void EnsureColumn(string name, string ddl)
        {
            using (var check = Cmd())
            {
                check.CommandText = "SELECT COUNT(*) FROM pragma_table_info('local_sales') WHERE name = $n;";
                check.Parameters.AddWithValue("$n", name);
                if (Convert.ToInt32(check.ExecuteScalar()) > 0) return;
            }
            using (var alter = Cmd())
            {
                alter.CommandText = "ALTER TABLE local_sales ADD COLUMN " + name + " " + ddl + ";";
                alter.ExecuteNonQuery();
            }
        }

        public void Add(OutboxOpRef op, SaleBuilder sale) { Add(op, sale, sale.ShiftId); }

        /// <summary>Add with an explicit local shift grouping id (the sale payload
        /// may carry the SERVER shift id while the local journal groups by the
        /// locally-known id until the server id is adopted).</summary>
        public void Add(OutboxOpRef op, SaleBuilder sale, string shiftId)
        {
            // Payment exposes fields, not properties: IncludeFields is required.
            // Lines are serialized the same way: the receipt reprint (R4-C05)
            // rebuilds the sale from them.
            var payments = JsonSerializer.Serialize(sale.Payments, FieldJson);
            var lines = JsonSerializer.Serialize(sale.Lines, FieldJson);
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "INSERT OR IGNORE INTO local_sales" +
                    " (op_id, shift_id, total, payments, customer_id, customer_name, status, lines, discount, created_at)" +
                    " VALUES ($id, $shift, $total, $pay, $cid, $cname, 'completed', $lines, $disc, $at);";
                cmd.Parameters.AddWithValue("$id", op.OpId);
                cmd.Parameters.AddWithValue("$shift", (object)shiftId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$total", sale.Total);
                cmd.Parameters.AddWithValue("$pay", payments);
                cmd.Parameters.AddWithValue("$cid", (object)sale.CustomerId ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$cname", (object)sale.CustomerName ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$lines", lines);
                cmd.Parameters.AddWithValue("$disc", sale.DiscountAmount);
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

        public void MarkVoided(string opId)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText = "UPDATE local_sales SET status = 'voided' WHERE op_id = $id;";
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
                    "SELECT op_id, shift_id, total, payments, customer_id, customer_name, status, lines, discount, created_at" +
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
                    "SELECT op_id, shift_id, total, payments, customer_id, customer_name, status, lines, discount, created_at" +
                    " FROM local_sales ORDER BY created_at DESC LIMIT $lim;";
                cmd.Parameters.AddWithValue("$lim", limit);
                using (var r = cmd.ExecuteReader()) while (r.Read()) list.Add(Read(r));
            }
            return list;
        }

        public Entry Get(string opId)
        {
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT op_id, shift_id, total, payments, customer_id, customer_name, status, lines, discount, created_at" +
                    " FROM local_sales WHERE op_id = $id;";
                cmd.Parameters.AddWithValue("$id", opId);
                using (var r = cmd.ExecuteReader())
                    if (r.Read()) return Read(r);
                return null;
            }
        }

        /// <summary>Rebuild a sale from a journal row for a receipt reprint. Never
        /// calls Close(): the stored payments already balance the sale. Returns
        /// null when the row has no stored lines (rows written before R4-C05).</summary>
        public static SaleBuilder RehydrateSale(Entry entry)
        {
            if (entry == null) return null;
            if (string.IsNullOrWhiteSpace(entry.LinesJson)) return null;
            var sale = new SaleBuilder
            {
                ShiftId = entry.ShiftId,
                CustomerId = entry.CustomerId,
                CustomerName = entry.CustomerName,
            };
            try
            {
                using (var doc = JsonDocument.Parse(entry.LinesJson))
                {
                    if (doc.RootElement.ValueKind != JsonValueKind.Array) return null;
                    foreach (var l in doc.RootElement.EnumerateArray())
                    {
                        var name = l.TryGetProperty("Name", out var n) ? n.GetString() : null;
                        var qty = l.TryGetProperty("Qty", out var q) ? q.GetDecimal() : 0m;
                        var price = l.TryGetProperty("UnitPrice", out var p) ? p.GetDecimal() : 0m;
                        if (string.IsNullOrWhiteSpace(name) || qty <= 0 || price < 0) continue;
                        sale.AddLine(new SaleLine
                        {
                            ProductId = l.TryGetProperty("ProductId", out var pid) ? pid.GetString() : null,
                            Name = name,
                            Qty = qty,
                            UnitPrice = price,
                            DiscountAmount = l.TryGetProperty("DiscountAmount", out var d) ? d.GetDecimal() : 0m,
                            IsWeightBased = l.TryGetProperty("IsWeightBased", out var w) && w.ValueKind == JsonValueKind.True,
                        });
                    }
                }
            }
            catch (JsonException) { return null; }
            if (sale.Lines.Count == 0) return null;
            if (entry.Discount > 0) sale.SetDiscount(entry.Discount);
            try
            {
                using (var doc = JsonDocument.Parse(entry.PaymentsJson ?? "[]"))
                {
                    foreach (var p in doc.RootElement.EnumerateArray())
                    {
                        var method = p.TryGetProperty("Method", out var m) ? m.GetString() : null;
                        var amount = p.TryGetProperty("Amount", out var a) ? a.GetDecimal() : 0m;
                        if (method == null || !SaleBuilder.AllowedMethods.Contains(method) || amount <= 0) continue;
                        sale.AddPayment(method, amount);
                    }
                }
            }
            catch (JsonException) { /* Corrupt payments: reprint without payment rows. */ }
            return sale;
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
                LinesJson = r.GetString(7),
                Discount = Convert.ToDecimal(r.GetDouble(8)),
                CreatedAt = DateTimeOffset.Parse(r.GetString(9)),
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
