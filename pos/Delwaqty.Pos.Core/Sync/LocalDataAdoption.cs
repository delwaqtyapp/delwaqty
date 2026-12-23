using System;
using System.Collections.Generic;
using System.IO;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sales;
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
        /// <summary>Rows in any table of the scope's databases (id_map, customers, ...).</summary>
        public int TotalRows;
        /// <summary>A non-empty shift.json: an open shift is data too.</summary>
        public bool ShiftOpen;

        /// <summary>Null when the move may run; otherwise why it must not (machine code).</summary>
        public string Blocker;

        /// <summary>
        /// True when the scope holds ANY row, not just sales or items: a scope
        /// whose pos.db only carries id_map rows still belongs to somebody and
        /// must never be replaced.
        /// </summary>
        public bool HasAnything { get { return TotalRows > 0 || ShiftOpen; } }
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

        /// <summary>Marker in the shop scope: the buyer was asked and said no.</summary>
        public const string DeclinedMarkerName = "adoption.declined";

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
            if (File.Exists(Path.Combine(to, DeclinedMarkerName))) return null; // asked once, answered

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
                if (existing.HasAnything) plan.Blocker = "SHOP_HAS_DATA";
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

        /// <summary>
        /// Remember that the buyer was asked and said no, so a relaunch does not
        /// ask again (the shop scope exists by then, and re-offering the same
        /// question every morning is how a useful prompt becomes noise).
        /// </summary>
        public static void MarkDeclined(AdoptionPlan plan)
        {
            if (plan == null || string.IsNullOrEmpty(plan.ToScopeDir)) return;
            Directory.CreateDirectory(plan.ToScopeDir);
            File.WriteAllText(Path.Combine(plan.ToScopeDir, DeclinedMarkerName),
                DateTimeOffset.UtcNow.ToString("o"));
        }

        /// <summary>Items still carrying a local-only id: never on the server, so they need publishing.</summary>
        public static List<RetailProduct> UnpublishedProducts(RetailCatalogCache cache)
        {
            var list = new List<RetailProduct>();
            if (cache == null) return list;
            foreach (var p in cache.All())
                if (p.Id != null && p.Id.StartsWith("local-", StringComparison.Ordinal)) list.Add(p);
            return list;
        }

        /// <summary>Publish every item that still has a local id (the retry path).</summary>
        public static Task<int> PublishUnpublishedAsync(RetailCatalogCache cache,
            Func<RetailProduct, Task<string>> createOnServer)
        {
            return PublishProductsAsync(cache, UnpublishedProducts(cache), createOnServer);
        }

        /// <summary>One item that stayed local, and whether retrying alone can ever
        /// publish it. A refusal the item itself causes (fractional stock, medicine,
        /// a price the platform cannot hold) needs the merchant to edit the item;
        /// a connection/server failure is retried on the next launch. The text must
        /// never promise a retry for the first kind.</summary>
        public sealed class PublishFailure
        {
            public string ItemName;
            /// <summary>Arabic merchant sentence: the problem and what to do.</summary>
            public string Reason;
            /// <summary>True: only editing the item can publish it. False: retryable.</summary>
            public bool NeedsItemFix;
            public override string ToString() { return ItemName + " — " + Reason; }
        }

        /// <summary>What a publish sweep did, failures named: an item that stayed
        /// local must reach the merchant as a sentence, not as silence.</summary>
        public sealed class PublishResult
        {
            public int Published;
            public readonly List<PublishFailure> Failures = new List<PublishFailure>();

            public int NeedsItemFixCount
            {
                get { var n = 0; foreach (var f in Failures) if (f.NeedsItemFix) n++; return n; }
            }

            public int RetryableCount { get { return Failures.Count - NeedsItemFixCount; } }

            /// <summary>
            /// The whole warning as the merchant reads it: the two kinds separated,
            /// each group capped at <paramref name="maxShownPerGroup"/> lines with
            /// the rest counted out loud ("والباقي كذا صنف"), never silently cut.
            /// </summary>
            public string MerchantMessage(int maxShownPerGroup = 5)
            {
                var lines = new List<string>
                {
                    "فيه " + Failures.Count + " صنف لسه ما اتنشرش للمنصة وفضل على الكاشير، " +
                    "وهو شغال على الكاشير زى ما هو:",
                };
                AddGroup(lines, needsItemFix: true, maxShownPerGroup,
                    "اللى محتاج تعديل منك قبل ما يتنشر — مش هيتنشر لوحده مهما اتحاول تانى");
                AddGroup(lines, needsItemFix: false, maxShownPerGroup,
                    "اللى هيتحاول نشره تانى مع التشغيل الجاى");
                return string.Join("\n", lines);
            }

            private void AddGroup(List<string> lines, bool needsItemFix, int maxShown, string title)
            {
                var group = new List<PublishFailure>();
                foreach (var f in Failures) if (f.NeedsItemFix == needsItemFix) group.Add(f);
                if (group.Count == 0) return;
                lines.Add(title + " (" + group.Count + "):");
                var shown = Math.Min(maxShown, group.Count);
                for (var i = 0; i < shown; i++) lines.Add("• " + group[i]);
                if (group.Count > shown)
                    lines.Add("والباقي " + (group.Count - shown) + " صنف" +
                              (needsItemFix ? " محتاج تعديل زيهم." : " هيتحاول نشره تانى زيهم."));
            }
        }

        public static Task<PublishResult> PublishUnpublishedWithReportAsync(RetailCatalogCache cache,
            Func<RetailProduct, Task<string>> createOnServer)
        {
            return PublishProductsWithReportAsync(cache, UnpublishedProducts(cache), createOnServer);
        }

        /// <summary>
        /// How long the startup publish sweep may legitimately take: a base
        /// plus a per-item allowance covering one sequential POST bounded by
        /// HttpClient's default 100-second timeout, plus the local re-key.
        /// A fixed cap (the old 30 seconds for the whole sweep) is wrong for
        /// a large import: hundreds of items on a slow connection pass it
        /// in normal operation.
        /// </summary>
        public static int PublishWaitSeconds(int waiting)
        {
            if (waiting <= 0) return 30;
            return (int)Math.Min(int.MaxValue, 30L + waiting * 105L);
        }

        /// <summary>
        /// Run the publish sweep to completion and wait for it - never
        /// abandon it while it is still creating products. Abandoning is
        /// how duplicates are born: the caller closed the cache and told
        /// the merchant "will retry next launch" while the sweep kept
        /// POSTing in the background, every created item then failed its
        /// cache write on the closed cache, stayed local-, and was created
        /// again on the next launch. The scaled budget is only how long
        /// one wait slice lasts; if it passes, we keep waiting, because
        /// each POST is itself time-bounded so the sweep always ends, and
        /// an item created on the platform is re-keyed in this same sweep
        /// before any retry could ever see it as local- again.
        /// </summary>
        public static PublishResult PublishUnpublishedBlocking(RetailCatalogCache cache,
            Func<RetailProduct, Task<string>> createOnServer)
        {
            if (cache == null || createOnServer == null) return new PublishResult();
            var waiting = UnpublishedProducts(cache).Count;
            // Off the caller's thread: the caller is the startup/UI thread,
            // and no continuation may need it to make progress.
            var task = Task.Run(() => PublishUnpublishedWithReportAsync(cache, createOnServer));
            while (!task.Wait(TimeSpan.FromSeconds(PublishWaitSeconds(waiting))))
            {
                // Budget passed but the sweep is still creating products:
                // keep waiting instead of abandoning it mid-flight.
            }
            return task.Result;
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
            return (await PublishProductsWithReportAsync(cache, products, createOnServer)
                .ConfigureAwait(false)).Published;
        }

        public static async Task<PublishResult> PublishProductsWithReportAsync(RetailCatalogCache cache,
            IList<RetailProduct> products, Func<RetailProduct, Task<string>> createOnServer)
        {
            var result = new PublishResult();
            if (cache == null || products == null || createOnServer == null) return result;
            foreach (var p in products)
            {
                string serverId;
                try { serverId = await createOnServer(p).ConfigureAwait(false); }
                catch (PublishRefusalException ex)
                {
                    // Permanent until the merchant edits the item; the message is
                    // already the Arabic merchant sentence.
                    result.Failures.Add(new PublishFailure
                    {
                        ItemName = p.NameAr ?? p.Name ?? p.Id,
                        Reason = ex.Message,
                        NeedsItemFix = true,
                    });
                    continue;
                }
                catch (Exception)
                {
                    // Connection, timeout or server: retryable, and the technical
                    // message (English, stack-flavoured) never reaches the merchant.
                    result.Failures.Add(new PublishFailure
                    {
                        ItemName = p.NameAr ?? p.Name ?? p.Id,
                        Reason = "ما وصلش للمنصة (الاتصال أو الخادم) — اتأكد إن النت شغال، " +
                                 "وهيتحاول نشره تانى مع التشغيل الجاى.",
                        NeedsItemFix = false,
                    });
                    continue;
                }
                if (string.IsNullOrEmpty(serverId))
                {
                    result.Failures.Add(new PublishFailure
                    {
                        ItemName = p.NameAr ?? p.Name ?? p.Id,
                        Reason = "المنصة ما رجّعتش رقم للصنف — هيتحاول نشره تانى مع التشغيل الجاى.",
                        NeedsItemFix = false,
                    });
                    continue;
                }
                var localId = p.Id;
                try
                {
                    RekeyPublished(cache, p, serverId);
                }
                catch (Exception)
                {
                    // The item now exists on the platform. It must never be
                    // left carrying its local- id, or the next sweep creates
                    // it again as a duplicate. Dropping the local row is
                    // the safe side: the platform row comes back on the
                    // next catalogue pull, and nothing is created twice.
                    var dropped = false;
                    try { cache.Delete(localId); dropped = true; } catch { }
                    if (!dropped)
                        result.Failures.Add(new PublishFailure
                        {
                            ItemName = p.NameAr ?? p.Name ?? localId,
                            Reason = "الصنف اتنشر للمنصة لكن الكاشير ما قدرش يحدّث سجله المحلى — " +
                                     "ما تستوردش الصنف تانى، وهيظهر مع مزامنة الكتالوج الجاية.",
                            NeedsItemFix = true,
                        });
                }
                result.Published++;
            }
            return result;
        }

        /// <summary>
        /// Move a just-created item from its local- id to its server id in
        /// one transaction: the local row and the server row never coexist
        /// (a surviving local- row is what a later sweep would publish
        /// again as a duplicate) and neither is lost halfway.
        /// </summary>
        private static void RekeyPublished(RetailCatalogCache cache, RetailProduct p, string serverId)
        {
            var localId = p.Id;
            var importOverride = p.ImportOverride;
            p.Id = serverId;
            // Publishing is the push an import-created row's override waits
            // for (#1850 over #1848): the platform now holds every field, so
            // the override must not ride onto the server row, or every later
            // pull would re-apply the imported values over the server's.
            p.ImportOverride = null;
            var ownTransaction = false;
            try { cache.Begin(); ownTransaction = true; }
            catch (InvalidOperationException) { /* caller's transaction: atomic with theirs */ }
            try
            {
                if (!string.IsNullOrEmpty(localId) &&
                    !string.Equals(localId, serverId, StringComparison.Ordinal))
                    cache.Delete(localId);
                cache.Upsert(p);
                if (ownTransaction) cache.Commit();
            }
            catch
            {
                if (ownTransaction) cache.Rollback();
                p.Id = localId;
                p.ImportOverride = importOverride;
                throw;
            }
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
                    plan.TotalRows += TotalRows(pos);
                    plan.PendingOps += Count(pos, "outbox", "synced = 0");
                    plan.SyncedOps += Count(pos, "outbox", "synced <> 0");
                    plan.SalesRows += Count(pos, "local_sales", null);
                }
                if (File.Exists(sales))
                {
                    plan.TotalRows += TotalRows(sales);
                    // A legacy sales.db can hold the same rows the merged pos.db
                    // already imported: count only what is missing there, or the
                    // receipt shown to the buyer doubles their takings.
                    plan.SalesRows += CountRowsNotIn(sales, "local_sales", "op_id", null,
                        Keys(pos, "local_sales", "op_id"));
                    plan.PendingOps += CountRowsNotIn(sales, "outbox", "op_id", "synced = 0",
                        Keys(pos, "outbox", "op_id"));
                }
                if (File.Exists(products))
                {
                    plan.TotalRows += TotalRows(products);
                    plan.Products += Count(products, "products", null);
                }
                plan.ShiftOpen = NonEmptyShift(scopeDir);
            }
            catch
            {
                unreadable = scopeDir; // fail closed: an unreadable scope may hold a day's takings
            }
        }

        /// <summary>Rows across every table of one database (sqlite internals excluded).</summary>
        private static int TotalRows(string path)
        {
            var total = 0;
            using (var db = new SqliteConnection("Data Source=" + path + ";Mode=ReadOnly;Pooling=False"))
            {
                db.Open();
                var tables = new List<string>();
                using (var cmd = db.CreateCommand())
                {
                    // sync_seq is the till's order counter, one bookkeeping row that
                    // exists from the first open of any outbox. Counting it would make an
                    // opened-but-unused shop scope look like it holds shop data and block
                    // the adoption of a scope that is genuinely empty.
                    cmd.CommandText = "SELECT name FROM sqlite_master WHERE type='table'" +
                                      " AND name NOT LIKE 'sqlite_%' AND name <> 'sync_seq';";
                    using (var r = cmd.ExecuteReader())
                    {
                        while (r.Read()) tables.Add(r.GetString(0));
                    }
                }
                foreach (var table in tables)
                {
                    using (var cmd = db.CreateCommand())
                    {
                        // table names come from sqlite_master, never from user input.
                        cmd.CommandText = "SELECT COUNT(*) FROM \"" + table + "\";";
                        total += Convert.ToInt32(cmd.ExecuteScalar());
                    }
                }
            }
            return total;
        }

        /// <summary>One column's values in one table, or an empty set when the table is absent.</summary>
        private static HashSet<string> Keys(string path, string table, string column)
        {
            var keys = new HashSet<string>();
            if (!File.Exists(path)) return keys;
            using (var db = new SqliteConnection("Data Source=" + path + ";Mode=ReadOnly;Pooling=False"))
            {
                db.Open();
                using (var exists = db.CreateCommand())
                {
                    exists.CommandText = "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name=$t;";
                    exists.Parameters.AddWithValue("$t", table);
                    if (Convert.ToInt64(exists.ExecuteScalar()) == 0) return keys;
                }
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText = "SELECT \"" + column + "\" FROM \"" + table + "\";";
                    using (var r = cmd.ExecuteReader())
                    {
                        while (r.Read()) if (!r.IsDBNull(0)) keys.Add(r.GetString(0));
                    }
                }
            }
            return keys;
        }

        /// <summary>Rows of one table whose key is not already in the merged database.</summary>
        private static int CountRowsNotIn(string path, string table, string keyColumn, string where,
            HashSet<string> alreadyThere)
        {
            if (!File.Exists(path)) return 0;
            var count = 0;
            using (var db = new SqliteConnection("Data Source=" + path + ";Mode=ReadOnly;Pooling=False"))
            {
                db.Open();
                using (var exists = db.CreateCommand())
                {
                    exists.CommandText = "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name=$t;";
                    exists.Parameters.AddWithValue("$t", table);
                    if (Convert.ToInt64(exists.ExecuteScalar()) == 0) return 0;
                }
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText = "SELECT \"" + keyColumn + "\" FROM \"" + table + "\"" +
                        (where != null ? " WHERE " + where : "") + ";";
                    using (var r = cmd.ExecuteReader())
                    {
                        while (r.Read())
                        {
                            var key = r.IsDBNull(0) ? null : r.GetString(0);
                            if (key == null || !alreadyThere.Contains(key)) count++;
                        }
                    }
                }
            }
            return count;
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
