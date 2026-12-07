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

        public RetailCatalogCache(string path)
        {
            var cs = new SqliteConnectionStringBuilder { DataSource = path, Pooling = false }.ToString();
            // Pooling disabled: a pooled handle keeps the .db file locked after
            // Dispose on Windows, breaking migrations (File.Move), teardown and any
            // second opener. Stores here are long-lived, so pooling buys nothing.
            _db = new SqliteConnection(cs);
            try
            {
            _db.Open();
            using (var cmd = _db.CreateCommand())
            {
                cmd.CommandText =
                    "CREATE TABLE IF NOT EXISTS products (" +
                    " id TEXT PRIMARY KEY, name TEXT, name_ar TEXT, price REAL NOT NULL DEFAULT 0," +
                    " stock REAL, barcode TEXT, search_norm TEXT, updated_at TEXT, unit TEXT," +
                    " category TEXT, image TEXT, image_url TEXT, compare_at_price REAL, sku TEXT," +
                    " is_available INTEGER, scientific_name TEXT, form TEXT, concentration TEXT," +
                    " pack_size TEXT, prescription INTEGER);" +
                    "CREATE INDEX IF NOT EXISTS products_norm ON products(search_norm);";
                cmd.ExecuteNonQuery();
                EnsureLaterColumns(_db);
            }
            }
            catch
            {
                // Corrupt/unreadable db: release the handle so the file is
                // not left locked on Windows.
                _db.Dispose();
                throw;
            }
        }

        /// <summary>
        /// The columns added after the first shops installed. A database created before any of
        /// them existed gains the column rather than being recreated, so a shop keeps its
        /// catalogue - the same rule, in the same shape, for every column in one table.
        /// </summary>
        private static void EnsureLaterColumns(SqliteConnection db)
        {
            var present = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            using (var cmd = db.CreateCommand())
            {
                cmd.CommandText = "PRAGMA table_info(products);";
                using (var r = cmd.ExecuteReader())
                {
                    while (r.Read())
                    {
                        present.Add(r.GetString(1));
                    }
                }
            }
            foreach (var definition in LaterColumns)
            {
                var name = definition.Substring(0, definition.IndexOf(' '));
                if (present.Contains(name)) continue;
                using (var alter = db.CreateCommand())
                {
                    alter.CommandText = "ALTER TABLE products ADD COLUMN " + definition + ";";
                    alter.ExecuteNonQuery();
                }
            }
        }

        /// <summary>The one column list every reader and writer in this file uses.</summary>
        private const string Columns =
            "id, name, name_ar, price, stock, barcode, search_norm, updated_at, unit," +
            " category, image, image_url, compare_at_price, sku, is_available," +
            " scientific_name, form, concentration, pack_size, prescription";

        /// <summary>Columns added after the first shops installed, in the order they arrived.</summary>
        private static readonly string[] LaterColumns =
        {
            "unit TEXT", "category TEXT", "image TEXT", "image_url TEXT",
            "compare_at_price REAL", "sku TEXT", "is_available INTEGER",
            "scientific_name TEXT", "form TEXT", "concentration TEXT",
            "pack_size TEXT", "prescription INTEGER",
        };

        public void Upsert(RetailProduct p)
        {
            using (var cmd = _db.CreateCommand())
            {
                cmd.CommandText =
                    "INSERT OR REPLACE INTO products (" + Columns + ")" +
                    " VALUES ($id, $name, $ar, $price, $stock, $bc, $norm, $upd, $unit," +
                    " $cat, $img, $imgurl, $cap, $sku, $avail, $sci, $form, $conc, $pack, $presc);";
                cmd.Parameters.AddWithValue("$id", p.Id ?? "");
                cmd.Parameters.AddWithValue("$name", (object)p.Name ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$ar", (object)p.NameAr ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$price", p.Price);
                cmd.Parameters.AddWithValue("$stock", p.Stock.HasValue ? (object)p.Stock.Value : DBNull.Value);
                cmd.Parameters.AddWithValue("$bc", (object)p.Barcode ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$norm", p.SearchNorm ?? ArabicNormalizer.Normalize(
                    (p.NameAr ?? "") + " " + (p.Name ?? "")) ?? "");
                cmd.Parameters.AddWithValue("$upd", (object)p.UpdatedAt ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$unit", (object)NormalizeUnit(p.Unit) ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$cat", (object)p.Category ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$img", (object)p.Image ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$imgurl", (object)p.ImageUrl ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$cap", p.CompareAtPrice.HasValue ? (object)p.CompareAtPrice.Value : DBNull.Value);
                cmd.Parameters.AddWithValue("$sku", (object)p.Sku ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$avail", p.Available ? 1 : 0);
                cmd.Parameters.AddWithValue("$sci", (object)p.ScientificName ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$form", (object)p.Form ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$conc", (object)p.Concentration ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$pack", (object)p.PackSize ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$presc", p.Prescription.HasValue ? (object)(p.Prescription.Value ? 1 : 0) : DBNull.Value);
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
            using (var cmd = _db.CreateCommand())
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
                using (var cmd = _db.CreateCommand())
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
            hits.Sort((a, b) => b.Score.CompareTo(a.Score));
            if (hits.Count > limit) hits.RemoveRange(limit, hits.Count - limit);
            return hits;
        }

        /// <summary>Every row (used by the local-only item publish sweep).</summary>
        public List<RetailProduct> All()
        {
            var list = new List<RetailProduct>();
            using (var cmd = _db.CreateCommand())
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
            using (var cmd = _db.CreateCommand())
            {
                cmd.CommandText = "DELETE FROM products WHERE id = $id;";
                cmd.Parameters.AddWithValue("$id", id);
                cmd.ExecuteNonQuery();
            }
        }

        public RetailProduct ById(string id)
        {
            using (var cmd = _db.CreateCommand())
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
            using (var cmd = _db.CreateCommand())
            {
                cmd.CommandText = "SELECT count(*) FROM products;";
                return Convert.ToInt32(cmd.ExecuteScalar());
            }
        }

        /// <summary>kg and g are weights; anything else is a count. Lower-cased so a
        /// catalogue that says "KG" behaves like one that says "kg".</summary>
        public static string NormalizeUnit(string unit)
        {
            if (string.IsNullOrWhiteSpace(unit)) return null;
            return unit.Trim().ToLowerInvariant();
        }

        /// <summary>
        /// Read one row by column NAME rather than by ordinal. Four queries feed this method,
        /// and one of them was once left without the unit column - an ordinal-8 read on an
        /// eight-column result, which CI found. Reading by name means a column added to
        /// Columns cannot silently shift the one after it.
        /// </summary>
        private static RetailProduct Read(SqliteDataReader r)
        {
            return new RetailProduct
            {
                Id = Text(r, "id"),
                Name = Text(r, "name"),
                NameAr = Text(r, "name_ar"),
                Price = Number(r, "price") ?? 0m,
                Stock = Number(r, "stock"),
                Barcode = Text(r, "barcode"),
                SearchNorm = Text(r, "search_norm"),
                UpdatedAt = Text(r, "updated_at"),
                Unit = Text(r, "unit"),
                Category = Text(r, "category"),
                Image = Text(r, "image"),
                ImageUrl = Text(r, "image_url"),
                CompareAtPrice = Number(r, "compare_at_price"),
                Sku = Text(r, "sku"),
                Available = Flag(r, "is_available") ?? true,
                ScientificName = Text(r, "scientific_name"),
                Form = Text(r, "form"),
                Concentration = Text(r, "concentration"),
                PackSize = Text(r, "pack_size"),
                Prescription = Flag(r, "prescription"),
            };
        }

        private static string Text(SqliteDataReader r, string column)
        {
            var i = r.GetOrdinal(column);
            return r.IsDBNull(i) ? null : r.GetString(i);
        }

        private static decimal? Number(SqliteDataReader r, string column)
        {
            var i = r.GetOrdinal(column);
            return r.IsDBNull(i) ? (decimal?)null : Convert.ToDecimal(r.GetDouble(i));
        }

        private static bool? Flag(SqliteDataReader r, string column)
        {
            var i = r.GetOrdinal(column);
            return r.IsDBNull(i) ? (bool?)null : r.GetInt64(i) != 0;
        }

        public void Dispose() { _db.Dispose(); }
    }
}
