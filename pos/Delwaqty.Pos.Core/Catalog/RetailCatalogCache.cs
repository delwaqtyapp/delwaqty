using System;
using System.Collections.Generic;
using System.Linq;
using Delwaqty.Pos.Core.Text;
using Microsoft.Data.Sqlite;

namespace Delwaqty.Pos.Core.Catalog
{
    /// <summary>
    /// Local mirror of a retail merchant's products table for offline lookup.
    /// Scoring: exact barcode 1.0, prefix 1.0,
    /// word-boundary 0.9, substring 0.6, trigram word-similarity fallback for
    /// spelling variants.
    /// </summary>
    public sealed class RetailCatalogCache : IDisposable
    {
        private readonly SqliteConnection _db;

        /// <summary>The catalogue file. PosLocalDb ATTACHes it so a sale
        /// commit decrements local stock in the SAME transaction as the
        /// outbox op and the journal row (internal test 2026-12-11,
        /// defect 6) instead of leaving the shown balance stale until a
        /// pull overwrites it.</summary>
        public string DbPath { get; private set; }

        public RetailCatalogCache(string path)
        {
            DbPath = path;
            var cs = new SqliteConnectionStringBuilder { DataSource = path, Pooling = false }.ToString();
            // Pooling disabled: a pooled handle keeps the .db file locked after
            // Dispose on Windows, breaking migrations (File.Move), teardown and any
            // second opener. Stores here are long-lived, so pooling buys nothing.
            _db = new SqliteConnection(cs);
            try
            {
            _db.Open();
            using (var cmd = Command())
            {
                cmd.CommandText =
                    "CREATE TABLE IF NOT EXISTS products (" +
                    " id TEXT PRIMARY KEY, name TEXT, name_ar TEXT, price REAL NOT NULL DEFAULT 0," +
                    " stock REAL, barcode TEXT, search_norm TEXT, updated_at TEXT," +
                    " category TEXT, unit TEXT, compare_at_price REAL, image_url TEXT, sku TEXT," +
                    " available INTEGER NOT NULL DEFAULT 1, import_override TEXT," +
                    " is_medicine INTEGER NOT NULL DEFAULT 0);" +
                    "CREATE INDEX IF NOT EXISTS products_norm ON products(search_norm);";
                cmd.ExecuteNonQuery();
            }
            AddWidenedColumns();
            }
            catch
            {
                // Corrupt/unreadable db: release the handle so the file is
                // not left locked on Windows.
                _db.Dispose();
                throw;
            }
        }

        /// <summary>The product columns the widened pull (1264) adds, and their SQLite types.</summary>
        private static readonly string[,] WidenedColumns =
        {
            { "category", "TEXT" }, { "unit", "TEXT" }, { "compare_at_price", "REAL" },
            { "image_url", "TEXT" }, { "sku", "TEXT" }, { "available", "INTEGER NOT NULL DEFAULT 1" },
            { "import_override", "TEXT" },
            { "is_medicine", "INTEGER NOT NULL DEFAULT 0" },
        };

        /// <summary>The column list every product SELECT returns, in the order Read() expects.</summary>
        private const string Columns =
            "id, name, name_ar, price, stock, barcode, search_norm, updated_at," +
            " category, unit, compare_at_price, image_url, sku, available, import_override, is_medicine";

        /// <summary>
        /// A till that was already installed has a products table without these columns, and
        /// CREATE TABLE IF NOT EXISTS does nothing to it. Adding them on open is the whole
        /// local migration: there is no server to run one, and a till that cannot open its
        /// catalogue is a till that cannot sell.
        /// </summary>
        private void AddWidenedColumns()
        {
            var existing = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            using (var cmd = Command())
            {
                cmd.CommandText = "PRAGMA table_info(products);";
                using (var r = cmd.ExecuteReader())
                    while (r.Read()) existing.Add(r.GetString(1));
            }
            for (int i = 0; i < WidenedColumns.GetLength(0); i++)
            {
                var name = WidenedColumns[i, 0];
                if (existing.Contains(name)) continue;
                using (var cmd = Command())
                {
                    cmd.CommandText = "ALTER TABLE products ADD COLUMN " + name + " " + WidenedColumns[i, 1] + ";";
                    cmd.ExecuteNonQuery();
                }
            }
        }

        public void Upsert(RetailProduct p)
        {
            using (var cmd = Command())
            {
                cmd.CommandText =
                    "INSERT OR REPLACE INTO products" +
                    " (id, name, name_ar, price, stock, barcode, search_norm, updated_at," +
                    "  category, unit, compare_at_price, image_url, sku, available, import_override, is_medicine)" +
                    " VALUES ($id, $name, $ar, $price, $stock, $bc, $norm, $upd," +
                    "  $cat, $unit, $cmp, $img, $sku, $avail, $imp, $med);";
                cmd.Parameters.AddWithValue("$id", p.Id ?? "");
                cmd.Parameters.AddWithValue("$name", (object)p.Name ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$ar", (object)p.NameAr ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$price", p.Price);
                cmd.Parameters.AddWithValue("$stock", p.Stock.HasValue ? (object)p.Stock.Value : DBNull.Value);
                cmd.Parameters.AddWithValue("$bc", (object)p.Barcode ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$norm", p.SearchNorm ?? ArabicNormalizer.Normalize(
                    (p.NameAr ?? "") + " " + (p.Name ?? "")) ?? "");
                cmd.Parameters.AddWithValue("$upd", (object)p.UpdatedAt ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$cat", (object)p.Category ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$unit", (object)p.Unit ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$cmp", p.CompareAtPrice.HasValue ? (object)p.CompareAtPrice.Value : DBNull.Value);
                cmd.Parameters.AddWithValue("$img", (object)p.ImageUrl ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$sku", (object)p.Sku ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$avail", p.Available ? 1 : 0);
                cmd.Parameters.AddWithValue("$imp", (object)p.ImportOverride ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$med", p.IsMedicine ? 1 : 0);
                cmd.ExecuteNonQuery();
            }
        }

        public sealed class Hit
        {
            public RetailProduct Product;
            public double Score;
        }

        public List<Hit> Search(string query, int limit)
        {
            var hits = new List<Hit>();
            var norm = ArabicNormalizer.Normalize(query);
            var raw = (query ?? "").Trim();
            if (norm == null && raw.Length == 0) return hits;
            using (var cmd = Command())
            {
                cmd.CommandText =
                    "SELECT " + Columns +
                    " FROM products" +
                    " WHERE barcode = $raw OR search_norm LIKE '%' || $q || '%'" +
                    " LIMIT 500;";
                cmd.Parameters.AddWithValue("$raw", raw);
                cmd.Parameters.AddWithValue("$q", norm ?? "");
                using (var r = cmd.ExecuteReader())
                {
                    while (r.Read())
                    {
                        var p = Read(r);
                        double score = 0;
                        if (p.Barcode == raw && raw.Length > 0) score = 1.0;
                        else if (p.SearchNorm != null && norm != null)
                        {
                            if (p.SearchNorm.StartsWith(norm, StringComparison.Ordinal)) score = 1.0;
                            else if (p.SearchNorm.Contains(" " + norm)) score = 0.9;
                            else if (p.SearchNorm.Contains(norm)) score = 0.6;
                        }
                        if (score > 0) hits.Add(new Hit { Product = p, Score = score });
                    }
                }
            }
            if (hits.Count < limit && norm != null)
            {
                var seen = new HashSet<string>(hits.Select(h => h.Product.Id ?? ""));
                using (var cmd = Command())
                {
                    cmd.CommandText =
                        "SELECT " + Columns +
                        " FROM products;";
                    using (var r = cmd.ExecuteReader())
                    {
                        while (r.Read())
                        {
                            var p = Read(r);
                            if (seen.Contains(p.Id ?? "") || p.SearchNorm == null) continue;
                            var sim = TextSimilarity.WordSimilarity(norm, p.SearchNorm);
                            if (sim >= 0.4) hits.Add(new Hit { Product = p, Score = sim });
                        }
                    }
                }
            }
            // 1264: a product whose unit this build does not understand is not offered for
            // sale at all. The price is per unit, so pricing an unknown unit as a piece is a
            // wrong bill, and a bill is worse than a product the cashier cannot find.
            hits.RemoveAll(h => !h.Product.SellableAtThisTill);

            hits.Sort((a, b) => b.Score.CompareTo(a.Score));
            if (hits.Count > limit) hits.RemoveRange(limit, hits.Count - limit);
            return hits;
        }

        private SqliteTransaction _tx;

        /// <summary>
        /// Open the one transaction a catalogue import writes through: everything written until
        /// Commit lands together, and Rollback leaves the catalogue exactly as it was. One at a
        /// time - a second Begin is a programming error, not a queue.
        /// </summary>
        public void Begin()
        {
            if (_tx != null) throw new InvalidOperationException("the catalogue already has an open transaction");
            _tx = _db.BeginTransaction();
        }

        public void Commit()
        {
            if (_tx == null) return;
            _tx.Commit();
            _tx.Dispose();
            _tx = null;
        }

        /// <summary>Undo everything written since Begin.</summary>
        public void Rollback()
        {
            if (_tx == null) return;
            _tx.Rollback();
            _tx.Dispose();
            _tx = null;
        }

        /// <summary>A command on this connection, inside the open transaction when there is one.</summary>
        private SqliteCommand Command()
        {
            var cmd = _db.CreateCommand();
            if (_tx != null) cmd.Transaction = _tx;
            return cmd;
        }

        /// <summary>Every row (used by the local-only item publish sweep).</summary>
        public List<RetailProduct> All()
        {
            var list = new List<RetailProduct>();
            using (var cmd = Command())
            {
                cmd.CommandText =
                    "SELECT " + Columns + " FROM products;";
                using (var r = cmd.ExecuteReader())
                {
                    while (r.Read()) list.Add(Read(r));
                }
            }
            return list;
        }

        /// <summary>Drop one row (used when a local-only item gets its server id).</summary>
        public void Delete(string id)
        {
            if (string.IsNullOrEmpty(id)) return;
            using (var cmd = Command())
            {
                cmd.CommandText = "DELETE FROM products WHERE id = $id;";
                cmd.Parameters.AddWithValue("$id", id);
                cmd.ExecuteNonQuery();
            }
        }

        public RetailProduct ById(string id)
        {
            using (var cmd = Command())
            {
                cmd.CommandText =
                    "SELECT " + Columns +
                    " FROM products WHERE id = $id;";
                cmd.Parameters.AddWithValue("$id", id ?? "");
                using (var r = cmd.ExecuteReader())
                {
                    return r.Read() ? Read(r) : null;
                }
            }
        }

        public int Count()
        {
            using (var cmd = Command())
            {
                cmd.CommandText = "SELECT count(*) FROM products;";
                return Convert.ToInt32(cmd.ExecuteScalar());
            }
        }

        private static RetailProduct Read(SqliteDataReader r)
        {
            return new RetailProduct
            {
                Id = r.IsDBNull(0) ? null : r.GetString(0),
                Name = r.IsDBNull(1) ? null : r.GetString(1),
                NameAr = r.IsDBNull(2) ? null : r.GetString(2),
                Price = r.IsDBNull(3) ? 0m : Convert.ToDecimal(r.GetDouble(3)),
                Stock = r.IsDBNull(4) ? (decimal?)null : Convert.ToDecimal(r.GetDouble(4)),
                Barcode = r.IsDBNull(5) ? null : r.GetString(5),
                SearchNorm = r.IsDBNull(6) ? null : r.GetString(6),
                UpdatedAt = r.IsDBNull(7) ? null : r.GetString(7),
                Category = r.IsDBNull(8) ? null : r.GetString(8),
                Unit = r.IsDBNull(9) ? null : r.GetString(9),
                CompareAtPrice = r.IsDBNull(10) ? (decimal?)null : Convert.ToDecimal(r.GetDouble(10)),
                ImageUrl = r.IsDBNull(11) ? null : r.GetString(11),
                Sku = r.IsDBNull(12) ? null : r.GetString(12),
                Available = r.IsDBNull(13) ? true : r.GetInt64(13) != 0,
                ImportOverride = r.IsDBNull(14) ? null : r.GetString(14),
                IsMedicine = !r.IsDBNull(15) && r.GetInt64(15) != 0,
            };
        }

        public void Dispose()
        {
            // A half-written import must not survive the handle: an open transaction is rolled
            // back by SQLite on dispose, but say so here rather than relying on it.
            Rollback();
            _db.Dispose();
        }
    }
}
