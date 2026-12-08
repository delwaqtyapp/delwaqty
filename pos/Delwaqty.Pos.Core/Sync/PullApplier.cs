using System;
using System.Collections.Generic;
using System.Text.Json;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Text;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// Applies a cashier_sync_pull response to the local retail catalog cache.
    /// Re-applying the same payload is idempotent (plain upserts), so a
    /// retried or overlapping pull is safe.
    /// </summary>
    public static class PullApplier
    {
        public sealed class PosCustomer
        {
            // WPF binds {Binding Name}/{Binding Phone}/{Binding Balance} to
            // these in the customers grids - bindings only see PROPERTIES,
            // so fields here rendered as blank rows (found by the CI
            // screenshot tour).
            public string Id { get; set; }
            public string Name { get; set; }
            public string Phone { get; set; }
            public decimal Balance { get; set; }
        }

        public sealed class Summary
        {
            public int Products;
            public int Customers;
            public string OpenShiftId;
            /// <summary>
            /// The opening float the server holds for that shift, or null when it sent
            /// none. A till that closed the shift locally has already cleared its own
            /// float (the close carried it), so adopting the shift back without this
            /// would reconcile against zero and close later with an opening_float of 0.
            /// </summary>
            public decimal? OpenShiftFloat;
            /// <summary>
            /// This till's order value when the pull was REQUESTED (OutboxStore.NextSyncSeq).
            /// A pull response is a snapshot, and a close this till queued can be refused by
            /// the server after the request was made and before the response is applied: the
            /// snapshot's word about the shift is then older than the refusal, and adoption
            /// has to know which is newer. A counter, not the clock: the clock steps back.
            /// </summary>
            public long RequestedSeq;
            public string ServerTime;
            /// <summary>"id name" of each cached product a full pull removed (858).</summary>
            public readonly List<string> Removed = new List<string>();
            /// <summary>Ids the server reported as hard-deleted and that left the cache (857).</summary>
            public readonly List<string> Tombstoned = new List<string>();
            /// <summary>True only when the response said ok:true. The pull cursor may be
            /// saved ONLY then: a pull that failed must be asked for again, not skipped.</summary>
            public bool Ok;
            /// <summary>Where the next pull starts (857). Null when the server sent none.</summary>
            public PullCursorStore.Cursor Cursor;
            /// <summary>Arabic warning when a full pull came back empty and nothing was removed (858).</summary>
            public string Warning;
            public readonly List<PosCustomer> CustomerList = new List<PosCustomer>();
        }

        public static Summary Apply(string pullJson, RetailCatalogCache cache)
        {
            return Apply(pullJson, cache, false);
        }

        /// <summary>
        /// fullPull = the request carried no cursor, so the server's product list IS the
        /// shop's sellable catalogue (858: the server leaves out unavailable products). Only
        /// then are cached server products missing from it removed, and only when the
        /// response says ok:true and carries a products array. An empty list over a
        /// non-empty cache removes nothing and raises Warning: a shop with a genuinely empty
        /// catalogue and a pull that broke must not look the same. Ids starting "local-"
        /// (offline-created, not yet uploaded) are never removed. Callers must not call
        /// this at all on an error, a timeout or a retry after a failure.
        /// </summary>
        public static Summary Apply(string pullJson, RetailCatalogCache cache, bool fullPull)
        {
            var summary = new Summary();
            using (var doc = JsonDocument.Parse(pullJson))
            {
                var root = doc.RootElement;
                if (root.TryGetProperty("server_time", out var st) && st.ValueKind == JsonValueKind.String)
                    summary.ServerTime = st.GetString();

                var okFlag = root.TryGetProperty("ok", out var okEl) && okEl.ValueKind == JsonValueKind.True;
                var returned = new HashSet<string>();
                var sawProducts = false;
                if (root.TryGetProperty("products", out var products) &&
                    products.ValueKind == JsonValueKind.Array)
                {
                    sawProducts = true;
                    foreach (var el in products.EnumerateArray())
                    {
                        returned.Add(Str(el, "id") ?? "");
                        cache.Upsert(new RetailProduct
                        {
                            Id = Str(el, "id"),
                            Name = Str(el, "name"),
                            NameAr = Str(el, "name_ar"),
                            Price = Dec(el, "price") ?? 0m,
                            Stock = Dec(el, "stock"),
                            Barcode = Str(el, "barcode"),
                            UpdatedAt = Str(el, "updated_at"),
                        });
                        summary.Products++;
                    }
                }

                summary.Ok = okFlag;

                // 857: a product that no longer exists cannot appear in a changed-since
                // list, so the server reports it as a tombstone and the cache drops it.
                if (root.TryGetProperty("products_deleted", out var gone) && gone.ValueKind == JsonValueKind.Array)
                {
                    foreach (var el in gone.EnumerateArray())
                    {
                        var goneId = Str(el, "id");
                        if (string.IsNullOrEmpty(goneId)) continue;
                        // A product restored under the same id arrives in BOTH lists: live
                        // in products, and its old tombstone here. Within one response the
                        // live row is the newer fact for that key: both lists are cut by the
                        // same boundary, and the products list is the table's current state,
                        // so a row that is live now cannot also be deleted now - a tombstone
                        // for a live id is an older delete that a later insert superseded.
                        // It also has to win here rather than by ordering the two loops: the
                        // tombstone is behind the cursor after this response, so nothing
                        // would ever put the product back.
                        if (returned.Contains(goneId)) continue;
                        cache.Delete(goneId);
                        summary.Tombstoned.Add(goneId);
                    }
                }

                if (root.TryGetProperty("cursor", out var curEl) && curEl.ValueKind == JsonValueKind.Object)
                {
                    var cur = new PullCursorStore.Cursor();
                    cur.ProductsSince = Str(curEl, "products_since");
                    cur.CustomersSince = Str(curEl, "customers_since");
                    if (curEl.TryGetProperty("ledger_after", out var la) && la.ValueKind == JsonValueKind.Number &&
                        la.TryGetInt64(out var ledgerAfter))
                        cur.LedgerAfter = ledgerAfter;
                    summary.Cursor = cur;
                }

                if (fullPull && okFlag && sawProducts)
                {
                    var cached = cache.All();
                    if (summary.Products == 0)
                    {
                        if (cached.Count > 0)
                            summary.Warning = "وصلت قائمة الأصناف فارغة من الخادم فلم يُحذف أي صنف من هذا الجهاز. تأكد من الاتصال أو من حساب المتجر.";
                    }
                    else
                    {
                        foreach (var c in cached)
                        {
                            if (string.IsNullOrEmpty(c.Id) || c.Id.StartsWith("local-", StringComparison.Ordinal)) continue;
                            if (returned.Contains(c.Id)) continue;
                            cache.Delete(c.Id);
                            summary.Removed.Add(c.Id + " " + (c.NameAr ?? c.Name ?? ""));
                        }
                    }
                }

                if (root.TryGetProperty("customers", out var customers) &&
                    customers.ValueKind == JsonValueKind.Array)
                {
                    foreach (var el in customers.EnumerateArray())
                    {
                        // 861: the server sends the whole list, including the customers it
                        // has deactivated. A deactivated customer must not be selectable for
                        // a sale or a payment, so they never reach the picker at all.
                        if (el.TryGetProperty("is_active", out var activeEl) && activeEl.ValueKind == JsonValueKind.False)
                            continue;
                        summary.CustomerList.Add(new PosCustomer
                        {
                            Id = Str(el, "id"),
                            Name = Str(el, "name"),
                            Phone = Str(el, "phone"),
                            Balance = Dec(el, "balance") ?? 0m,
                        });
                        summary.Customers++;
                    }
                }

                if (root.TryGetProperty("open_shift", out var shift) &&
                    shift.ValueKind == JsonValueKind.Object)
                {
                    summary.OpenShiftId = Str(shift, "id");
                    summary.OpenShiftFloat = Dec(shift, "opening_float");
                }
            }
            return summary;
        }

        private static string Str(JsonElement el, string name)
        {
            return el.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String
                ? v.GetString()
                : null;
        }

        private static decimal? Dec(JsonElement el, string name)
        {
            if (!el.TryGetProperty(name, out var v)) return null;
            if (v.ValueKind == JsonValueKind.Number && v.TryGetDecimal(out var d)) return d;
            // Server JSON carries both money and quantities: price, balance and opening_float
            // are money, stock is a quantity and a shop selling by weight stocks 0.125. The
            // money parser's two decimals silently dropped that figure to null, so the till kept
            // a stale stock. The two-decimal rule is about what a person types, not about what
            // the server sends.
            //
            // INTENDED, not an oversight: money and quantity share three decimals on this path.
            // A server price of 12.505 now lands where it used to be dropped, which is the right
            // direction - a value the server sent is not this app's to discard - and the till
            // rounds for display with MoneyText.Money as it always has. One rule here, two
            // decimals where a person types, three where the server speaks.
            //
            // The SERVER parser, not the one for a typed box: that one refuses the shape 1.234
            // because a person could have meant 1234, and the server cannot have. Reading the
            // server's own 1.234 as an ambiguity would drop a weight the shop sells by.
            if (v.ValueKind == JsonValueKind.String && MoneyText.TryParseServerQuantity(v.GetString(), out var s)) return s;
            return null;
        }
    }
}
