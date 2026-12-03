using System;
using System.Collections.Generic;
using System.IO;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Catalog;
using Microsoft.Data.Sqlite;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>What the local-only scope holds and whether it can move into a shop.</summary>
    public sealed class AdoptionPlan
    {
        public string FromScopeDir;
        public string ToScopeDir;
        public string FromMerchantId;
        public string ToMerchantId;

        public int SalesRows;
        public int PendingOps;
        public int SyncedOps;
        public int Products;

        /// <summary>Null when the move may run; otherwise why it must not (machine code).</summary>
        public string Blocker;

        public bool HasAnything { get { return SalesRows + PendingOps + SyncedOps + Products > 0; } }
        public bool CanAdopt { get { return Blocker == null && HasAnything; } }
    }

    /// <summary>What the move actually did (diagnostics, tests, the receipt shown to the user).</summary>
    public sealed class AdoptionResult
    {
        public readonly List<string> MovedFiles = new List<string>();
        public int RewrittenOps;
        public int SalesRows;
        public int Products;
    }

    /// <summary>
    /// Moving a standalone buyer's local shop data into the shop they just became.
    ///
    /// A standalone buyer (an account with a subscription and no merchant) runs
    /// local-only: the till sells, prints and journals on this device under the
    /// scope "local-&lt;userId&gt;". The moment the account becomes a merchant, the
    /// app switches to that shop's scope, and without this the buyer's items,
    /// sales history and queued offline sales would be stranded in a scope the
    /// app no longer opens - sold goods would look like they never existed and
    /// a day's takings would never reach the shop's books.
    ///
    /// The move is offered once, never automatic: it touches money history, so
    /// the owner of the till says yes. It refuses (never half-does) when the
    /// shop scope already holds data, when either scope cannot be read, or when
    /// the two scopes are the same. Files are moved, not copied, and a failed
    /// move puts back what it already moved.
    ///
    /// Items are the one thing that cannot simply move: they were created with
    /// local ids and never reached the server, so they are read out, created
    /// under the real shop online, and re-keyed to their server ids.
    /// </summary>
    public static class LocalDataAdoption
    {
        /// <summary>The scope id a standalone buyer runs under (App builds the state with it).</summary>
        public static string LocalMerchantId(string userId)
        {
            return "local-" + (string.IsNullOrEmpty(userId) ? "account" : userId);
        }

        /// <summary>Data files that move. Device/account files (license.seal, session.cred) stay put.</summary>
        public static readonly string[] MovableFiles =
        {
            "pos.db", "outbox.db", "sales.db", "products.db", "shift.json",
        };

        /// <summary>
        /// Look at the local-only scope and the shop scope. Null when this
        /// account has no local-only data at all (the normal case: a buyer who
        /// never sold anything, or an account that was a merchant from day one).
        /// </summary>
        public static AdoptionPlan Inspect(string rootDir, string localMerchantId, string merchantId, string flavor)
        {
            if (string.IsNullOrEmpty(rootDir)) return null;
            if (string.IsNullOrEmpty(merchantId) || string.IsNullOrEmpty(localMerchantId)) return null;
            var from = MerchantScope.ScopeDir(rootDir, localMerchantId, flavor);
            var to = MerchantScope.ScopeDir(rootDir, merchantId, flavor);
            if (string.Equals(Path.GetFullPath(from), Path.GetFullPath(to), StringComparison.OrdinalIgnoreCase))
                return null; // already the same scope: nothing to adopt
            if (!Directory.Exists(from)) return null;

            var plan = new AdoptionPlan
            {
                FromScopeDir = from,
                ToScopeDir = to,
                FromMerchantId = localMerchantId,
                ToMerchantId = merchantId,
            };
            string unreadable;
            CountInto(plan, from, out unreadable);
            if (unreadable != null)
            {
                plan.Blocker = "UNREADABLE_LOCAL";
                return plan;
            }
            if (!plan.HasAnything) return null;

            if (Directory.Exists(to))
            {
                var existing = new AdoptionPlan();
                CountInto(existing, to, out unreadable);
                if (unreadable != null)
                {
                    plan.Blocker = "UNREADABLE_SHOP";
                    return plan;
                }
                if (existing.HasAnything || NonEmptyShift(to))
                    plan.Blocker = "SHOP_HAS_DATA";
            }
            return plan;
        }

        /// <summary>
        /// Do the move. Throws InvalidOperationException when the plan is not
        /// adoptable; on a failed move it puts back the files it already moved
        /// so the buyer is never left with half a shop.
        /// </summary>
        public static AdoptionResult Adopt(AdoptionPlan plan)
        {
            if (plan == null) throw new ArgumentNullException("plan");
            if (plan.Blocker != null)
                throw new InvalidOperationException("adoption blocked: " + plan.Blocker);
            if (!plan.HasAnything)
                throw new InvalidOperationException("adoption blocked: NOTHING_TO_MOVE");
            if (!Directory.Exists(plan.FromScopeDir))
                throw new InvalidOperationException("adoption blocked: LOCAL_SCOPE_MISSING");

            var result = new AdoptionResult { SalesRows = plan.SalesRows, Products = plan.Products };
            Directory.CreateDirectory(plan.ToScopeDir);

            var moved = new List<KeyValuePair<string, string>>();
            try
            {
                foreach (var name in MovableFiles)
                {
                    var from = Path.Combine(plan.FromScopeDir, name);
                    if (!File.Exists(from)) continue;
                    var to = Path.Combine(plan.ToScopeDir, name);
                    if (File.Exists(to)) File.Delete(to); // empty by Inspect's count, else it would have blocked
                    File.Move(from, to);
                    moved.Add(new KeyValuePair<string, string>(from, to));
                    result.MovedFiles.Add(name);
                }
            }
            catch
            {
                foreach (var pair in moved)
                {
                    try { if (File.Exists(pair.Value) && !File.Exists(pair.Key)) File.Move(pair.Value, pair.Key); }
                    catch { /* best effort: the caller reports the failure either way */ }
                }
                throw;
            }

            // Offline ops queued before the shop existed must upload under the
            // shop, not under "local-...". Ops carry the merchant at push time,
            // so only payloads that embed a merchant id need rewriting.
            result.RewrittenOps = RekeyPendingOps(Path.Combine(plan.ToScopeDir, "pos.db"),
                plan.FromMerchantId, plan.ToMerchantId);
            return result;
        }

        /// <summary>The items created while local-only, ready to be created under the real shop.</summary>
        public static List<RetailProduct> ReadProducts(string scopeDir)
        {
            var list = new List<RetailProduct>();
            var path = Path.Combine(scopeDir, "products.db");
            if (!File.Exists(path)) return list;
            using (var db = new SqliteConnection("Data Source=" + path + ";Mode=ReadOnly;Pooling=False"))
            {
                db.Open();
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText =
                        "SELECT id, name, name_ar, price, stock, barcode FROM products;";
                    using (var r = cmd.ExecuteReader())
                    {
                        while (r.Read())
                        {
                            list.Add(new RetailProduct
                            {
                                Id = r.IsDBNull(0) ? null : r.GetString(0),
                                Name = r.IsDBNull(1) ? null : r.GetString(1),
                                NameAr = r.IsDBNull(2) ? null : r.GetString(2),
                                Price = r.IsDBNull(3) ? 0m : Convert.ToDecimal(r.GetDouble(3)),
                                Stock = r.IsDBNull(4) ? (decimal?)null : Convert.ToDecimal(r.GetDouble(4)),
                                Barcode = r.IsDBNull(5) ? null : r.GetString(5),
                            });
                        }
                    }
                }
            }
            return list;
        }

        /// <summary>
        /// Create the local-only items under the real shop and re-key the cache
        /// to their server ids. An item that fails to reach the server keeps its
        /// local row (it can still be sold on this device) and is retried on the
        /// next launch, so nothing is lost by a flaky connection.
        /// </summary>
        public static async Task<int> PublishProductsAsync(RetailCatalogCache cache,
            IList<RetailProduct> products, Func<RetailProduct, Task<string>> createOnServer)
        {
            if (cache == null || products == null || createOnServer == null) return 0;
            var published = 0;
            foreach (var p in products)
            {
                string serverId;
                try { serverId = await createOnServer(p).ConfigureAwait(false); }
                catch { continue; }
                if (string.IsNullOrEmpty(serverId)) continue;
                var localId = p.Id;
                if (!string.IsNullOrEmpty(localId) && !string.Equals(localId, serverId, StringComparison.Ordinal))
                    cache.Delete(localId);
                p.Id = serverId;
                cache.Upsert(p);
                published++;
            }
            return published;
        }

        // ---- internals -------------------------------------------------------

        private static void CountInto(AdoptionPlan plan, string scopeDir, out string unreadable)
        {
            unreadable = null;
            var pos = Path.Combine(scopeDir, "pos.db");
            var sales = Path.Combine(scopeDir, "sales.db");
            var products = Path.Combine(scopeDir, "products.db");
            try
            {
                if (File.Exists(pos))
                {
                    plan.PendingOps += Count(pos, "outbox", "synced = 0");
                    plan.SyncedOps += Count(pos, "outbox", "synced <> 0");
                    plan.SalesRows += Count(pos, "local_sales", null);
                }
                if (File.Exists(sales))
                {
                    plan.SalesRows += Count(sales, "local_sales", null);
                    plan.PendingOps += Count(sales, "outbox", "synced = 0");
                }
                if (File.Exists(products)) plan.Products += Count(products, "products", null);
            }
            catch
            {
                unreadable = scopeDir; // fail closed: an unreadable scope may hold a day's takings
            }
        }

        private static int Count(string path, string table, string where)
        {
            using (var db = new SqliteConnection("Data Source=" + path + ";Mode=ReadOnly;Pooling=False"))
            {
                db.Open();
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText = "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name=$t;";
                    cmd.Parameters.AddWithValue("$t", table);
                    if (Convert.ToInt64(cmd.ExecuteScalar()) == 0) return 0;
                }
                using (var cmd = db.CreateCommand())
                {
                    // table/where are fixed literals from this file, never user input.
                    cmd.CommandText = "SELECT COUNT(*) FROM \"" + table + "\"" +
                        (where != null ? " WHERE " + where : "") + ";";
                    return Convert.ToInt32(cmd.ExecuteScalar());
                }
            }
        }

        private static bool NonEmptyShift(string scopeDir)
        {
            var shift = Path.Combine(scopeDir, "shift.json");
            if (!File.Exists(shift)) return false;
            try { return (File.ReadAllText(shift) ?? "").Trim().Length > 0; }
            catch { return true; }
        }

        private static int RekeyPendingOps(string posDbPath, string fromId, string toId)
        {
            if (!File.Exists(posDbPath)) return 0;
            if (string.IsNullOrEmpty(fromId) || string.IsNullOrEmpty(toId)) return 0;
            var rewritten = 0;
            using (var db = new SqliteConnection("Data Source=" + posDbPath + ";Mode=ReadWrite;Pooling=False"))
            {
                db.Open();
                var pending = new List<KeyValuePair<string, string>>();
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText = "SELECT op_id, payload FROM outbox WHERE synced = 0;";
                    using (var r = cmd.ExecuteReader())
                    {
                        while (r.Read()) pending.Add(new KeyValuePair<string, string>(r.GetString(0), r.GetString(1)));
                    }
                }
                foreach (var op in pending)
                {
                    var payload = op.Value ?? "";
                    if (payload.IndexOf("\"" + fromId + "\"", StringComparison.Ordinal) < 0) continue;
                    var replaced = payload.Replace("\"" + fromId + "\"", "\"" + toId + "\"");
                    using (var cmd = db.CreateCommand())
                    {
                        cmd.CommandText = "UPDATE outbox SET payload = $p WHERE op_id = $id AND synced = 0;";
                        cmd.Parameters.AddWithValue("$p", replaced);
                        cmd.Parameters.AddWithValue("$id", op.Key);
                        cmd.ExecuteNonQuery();
                    }
                    rewritten++;
                }
            }
            return rewritten;
        }
    }
}
