using System;
using Microsoft.Data.Sqlite;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// Where the last successful pull got to (857).
    ///
    /// Three cursors, not one: products and customers move on timestamps, the debt
    /// ledger on its bigint id, so a till whose clock jumps backwards cannot lose a
    /// ledger row. The server treats a cursor older than its 30-day retention as no
    /// cursor at all, so a till switched off for two months comes back with a full
    /// pull instead of a silently empty one.
    ///
    /// The cursor is only ever saved from a pull that came back ok:true. A failed or
    /// half-read pull leaves the previous cursor in place, so the next poll asks for
    /// the same window again rather than skipping over what it never applied.
    /// </summary>
    public sealed class PullCursorStore
    {
        private readonly SqliteConnection _db;

        public sealed class Cursor
        {
            public string ProductsSince;
            public string CustomersSince;
            public long? LedgerAfter;

            /// <summary>No cursor at all: the next pull is a full one.</summary>
            public bool IsEmpty
            {
                get
                {
                    return string.IsNullOrEmpty(ProductsSince) && string.IsNullOrEmpty(CustomersSince) && LedgerAfter == null;
                }
            }
        }

        public PullCursorStore(SqliteConnection db, bool createSchema = true)
        {
            _db = db;
            if (!createSchema) return;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "CREATE TABLE IF NOT EXISTS pull_cursor (" +
                    " merchant_id TEXT PRIMARY KEY," +
                    " products_since TEXT," +
                    " customers_since TEXT," +
                    " ledger_after INTEGER);";
                cmd.ExecuteNonQuery();
            }
        }

        private SqliteCommand Cmd()
        {
            return _db.CreateCommand();
        }

        public Cursor Read(string merchantId)
        {
            var c = new Cursor();
            if (string.IsNullOrEmpty(merchantId)) return c;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT products_since, customers_since, ledger_after FROM pull_cursor WHERE merchant_id = $m;";
                cmd.Parameters.AddWithValue("$m", merchantId);
                using (var r = cmd.ExecuteReader())
                {
                    if (r.Read())
                    {
                        if (!r.IsDBNull(0)) c.ProductsSince = r.GetString(0);
                        if (!r.IsDBNull(1)) c.CustomersSince = r.GetString(1);
                        if (!r.IsDBNull(2)) c.LedgerAfter = r.GetInt64(2);
                    }
                }
            }
            return c;
        }

        /// <summary>Only call this with a cursor the server returned on ok:true.</summary>
        public void Save(string merchantId, Cursor c)
        {
            if (string.IsNullOrEmpty(merchantId) || c == null) return;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "INSERT INTO pull_cursor (merchant_id, products_since, customers_since, ledger_after)" +
                    " VALUES ($m, $p, $c, $l)" +
                    " ON CONFLICT(merchant_id) DO UPDATE SET" +
                    " products_since = excluded.products_since," +
                    " customers_since = excluded.customers_since," +
                    " ledger_after = excluded.ledger_after;";
                cmd.Parameters.AddWithValue("$m", merchantId);
                cmd.Parameters.AddWithValue("$p", (object)c.ProductsSince ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$c", (object)c.CustomersSince ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$l", (object)c.LedgerAfter ?? DBNull.Value);
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>Forget the cursor: the next pull is a full one (a shop switch, or a
        /// server that lost its tombstones).</summary>
        public void Clear(string merchantId)
        {
            if (string.IsNullOrEmpty(merchantId)) return;
            using (var cmd = Cmd())
            {
                cmd.CommandText = "DELETE FROM pull_cursor WHERE merchant_id = $m;";
                cmd.Parameters.AddWithValue("$m", merchantId);
                cmd.ExecuteNonQuery();
            }
        }
    }
}
