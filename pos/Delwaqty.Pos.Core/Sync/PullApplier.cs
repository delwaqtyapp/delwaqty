using System;
using System.Collections.Generic;
using System.Text.Json;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Licensing;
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
            /// <summary>"id name" of each product whose import edits this pull would have
            /// reverted, removed or tombstoned, and which were kept on this device instead
            /// because the platform has not been told about them yet. Named, never silent.</summary>
            public readonly List<string> KeptLocalEdits = new List<string>();
            /// <summary>True only when the response said ok:true. The pull cursor may be
            /// saved ONLY then: a pull that failed must be asked for again, not skipped.</summary>
            public bool Ok;
            /// <summary>Where the next pull starts (857). Null when the server sent none.</summary>
            public PullCursorStore.Cursor Cursor;
            /// <summary>Arabic warning when a full pull came back empty and nothing was removed (858).</summary>
            public string Warning;
            public readonly List<PosCustomer> CustomerList = new List<PosCustomer>();
            /// <summary>1355: the pharmacy-license verdict this pull carried, or null
            /// when it carried none (an older server). The caller saves it only on
            /// ok:true, next to the cursor, for the same reason.</summary>
            public PharmacyLicenseState PharmacyLicense;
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
        /// (offline-created or import-created, not yet uploaded) are never removed, and
        /// neither is a row carrying import edits (ImportOverride): its imported fields
        /// are re-applied over the server row, and a tombstone for it is reported in
        /// KeptLocalEdits instead of deleting goods the platform never received.
        /// Callers must not call
        /// this at all on an error, a timeout or a retry after a failure.
        /// </summary>
        public static Summary Apply(string pullJson, RetailCatalogCache cache, bool fullPull)
        {
            var summary = new Summary();
            var keptIds = new HashSet<string>();
            // PHASE 1 - read the whole window and decide every write, and write nothing.
            // A figure this till cannot read stops the pull here, before a row has moved.
            // The old loop wrote as it read, so a refusal part-way through left half the
            // catalogue at the new prices and half at the old: neither stale nor right, and
            // no screen said which rows moved. Everything down to PHASE 2 reads the cache
            // and fills these three lists.
            var upserts = new List<RetailProduct>();
            var deletes = new List<string>();
            using (var doc = JsonDocument.Parse(pullJson))
            {
                var root = doc.RootElement;
                if (root.TryGetProperty("server_time", out var st) && st.ValueKind == JsonValueKind.String)
                    summary.ServerTime = st.GetString();

                var okFlag = root.TryGetProperty("ok", out var okEl) && okEl.ValueKind == JsonValueKind.True;

                // 1355: read the license verdict before the products, because it
                // decides what a medicine row in this same pull may do. The
                // verdict's own server_time is its verification moment, so it is
                // fresh by construction here; the offline window runs from it.
                var verifiedAt = PharmacyLicenseState.ParseVerifiedAt(summary.ServerTime, DateTimeOffset.UtcNow);
                if (root.TryGetProperty("pharmacy_license", out var licEl) &&
                    licEl.ValueKind == JsonValueKind.Object)
                {
                    summary.PharmacyLicense = new PharmacyLicenseState
                    {
                        Status = Str(licEl, "status"),
                        Approved = licEl.TryGetProperty("approved", out var apprEl) &&
                                   apprEl.ValueKind == JsonValueKind.True,
                        ExpiresOn = PharmacyLicenseState.ParseExpiry(Str(licEl, "expires_at")),
                        LastVerifiedAt = verifiedAt,
                    };
                }
                var pharmacyLicensed = summary.PharmacyLicense != null &&
                                       summary.PharmacyLicense.IsLicensed(verifiedAt);
                var returned = new HashSet<string>();
                var sawProducts = false;
                if (root.TryGetProperty("products", out var products) &&
                    products.ValueKind == JsonValueKind.Array)
                {
                    sawProducts = true;
                    foreach (var el in products.EnumerateArray())
                    {
                        returned.Add(Str(el, "id") ?? "");
                        // 1264: a pull older than the widened payload simply does not carry
                        // these keys, and every one of them stays at its default rather than
                        // being written as empty - the same rule the import keeps for a blank
                        // cell. The unit is lowercased because the server's CHECK is exact and
                        // "Kg" from a hand-edited row must not read as an unknown unit.
                        var unit = Str(el, "unit");
                        if (unit != null)
                        {
                            unit = unit.Trim().ToLowerInvariant();
                            if (unit.Length == 0) unit = null;
                        }
                        var available = true;
                        if (el.TryGetProperty("available", out var availEl) && availEl.ValueKind == JsonValueKind.False)
                            available = false;
                        // 1355: an older pull carries no is_medicine and the row
                        // stays unflagged, the same default rule as 1264. The
                        // server only sends a medicine row while the proof
                        // holds; if one arrives without it, it lands flagged
                        // and unavailable rather than sellable.
                        var isMedicine = el.TryGetProperty("is_medicine", out var medEl) &&
                                         medEl.ValueKind == JsonValueKind.True;
                        var productId = Str(el, "id");
                        var who = "الصنف " + (string.IsNullOrEmpty(productId) ? "(بدون رقم)" : productId);
                        var product = new RetailProduct
                        {
                            Id = productId,
                            Name = Str(el, "name"),
                            NameAr = Str(el, "name_ar"),
                            // price is money, and products.price is NOT NULL on the server:
                            // a row without a readable one is a malformed response, not a
                            // product the shop gives away at 0.00.
                            Price = Money(el, "price", who),
                            Stock = Dec(el, "stock", who),
                            Barcode = Str(el, "barcode"),
                            UpdatedAt = Str(el, "updated_at"),
                            Category = Str(el, "category"),
                            Unit = unit,
                            CompareAtPrice = Dec(el, "compare_at_price", who),
                            ImageUrl = Str(el, "image_url"),
                            Sku = Str(el, "sku"),
                            Available = available,
                            IsMedicine = isMedicine,
                        };
                        // An import on this device edited this product and the
                        // platform has not been told yet: the server row is the
                        // older fact for the fields the import filled in, so they
                        // are re-applied rather than reverted silently.
                        if (!string.IsNullOrEmpty(product.Id))
                        {
                            var cachedRow = cache.ById(product.Id);
                            if (cachedRow != null && ImportOverride.Has(cachedRow.ImportOverride))
                            {
                                if (ImportOverride.ApplyTo(product, cachedRow.ImportOverride))
                                    AddKeptLocalEdit(summary, keptIds, product.Id, product.NameAr ?? product.Name);
                                product.ImportOverride = cachedRow.ImportOverride;
                            }
                        }
                        // The license verdict outranks an import edit too: a
                        // medicine row this shop may not sell today is cached
                        // flagged and unavailable, whatever the import said.
                        if (product.IsMedicine && !pharmacyLicensed)
                            product.Available = false;
                        upserts.Add(product);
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
                        // Imported edits the platform never received outrank a
                        // tombstone on this device: deleting the row would lose
                        // the shop's goods with no record anywhere. Kept and named.
                        var goneRow = cache.ById(goneId);
                        if (goneRow != null && ImportOverride.Has(goneRow.ImportOverride))
                        {
                            AddKeptLocalEdit(summary, keptIds, goneId, goneRow.NameAr ?? goneRow.Name);
                            continue;
                        }
                        // 1355: the server reports a medicine row as gone the
                        // moment the license proof stops holding. The row is
                        // kept, flagged unavailable, so receipts and stock
                        // history keep their product; it returns to sale by
                        // itself when a later pull carries it again. Named in
                        // Removed, never silent.
                        if (goneRow != null && goneRow.IsMedicine && !pharmacyLicensed)
                        {
                            goneRow.Available = false;
                            upserts.Add(goneRow);
                            summary.Removed.Add(goneId + " " + (goneRow.NameAr ?? goneRow.Name ?? ""));
                            continue;
                        }
                        deletes.Add(goneId);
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
                            // Not returned (unavailable on the server, or never
                            // uploaded) but carrying import edits: removing it
                            // would delete the shop's imported goods silently.
                            if (ImportOverride.Has(c.ImportOverride))
                            {
                                AddKeptLocalEdit(summary, keptIds, c.Id, c.NameAr ?? c.Name);
                                continue;
                            }
                            // 1355: a medicine row missing from a full pull
                            // because the license proof stopped holding is
                            // kept flagged, exactly as its tombstone is.
                            if (c.IsMedicine && !pharmacyLicensed)
                            {
                                c.Available = false;
                                upserts.Add(c);
                                summary.Removed.Add(c.Id + " " + (c.NameAr ?? c.Name ?? ""));
                                continue;
                            }
                            deletes.Add(c.Id);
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
                        var customerId = Str(el, "id");
                        summary.CustomerList.Add(new PosCustomer
                        {
                            Id = customerId,
                            Name = Str(el, "name"),
                            Phone = Str(el, "phone"),
                            // A balance that cannot be read refuses (see Dec). An ABSENT one
                            // stays 0: 929 is the migration that added the debt ledger, so a
                            // pull from an older server says nothing about a balance, and
                            // nothing is the true reading rather than a guess at zero.
                            Balance = Dec(el, "balance",
                                "العميل " + (string.IsNullOrEmpty(customerId) ? "(بدون رقم)" : customerId)) ?? 0m,
                        });
                        summary.Customers++;
                    }
                }

                if (root.TryGetProperty("open_shift", out var shift) &&
                    shift.ValueKind == JsonValueKind.Object)
                {
                    summary.OpenShiftId = Str(shift, "id");
                    summary.OpenShiftFloat = Dec(shift, "opening_float", "الوردية المفتوحة");
                }
            }

            // PHASE 2 - write. One transaction, unless the caller already opened one (an
            // import, whose boundary is the pull's too): the catalogue is either the whole
            // window or exactly what it was. A failure in the write itself (a full disk, a
            // locked file) is what this half covers; the figures were already validated.
            var ownTransaction = false;
            try
            {
                cache.Begin();
                ownTransaction = true;
            }
            catch (InvalidOperationException)
            {
                // The cache already has an open transaction: the caller's boundary is the
                // pull's, and committing it here would commit their half-finished work.
            }
            try
            {
                foreach (var p in upserts) cache.Upsert(p);
                foreach (var id in deletes) cache.Delete(id);
                if (ownTransaction) cache.Commit();
            }
            catch
            {
                if (ownTransaction) cache.Rollback();
                throw;
            }
            return summary;
        }

        /// <summary>One kept product is named once, however many of this
        /// pull's lists tried to take it: a tombstoned import edit in a full
        /// pull is also missing from the returned list, and counting it at
        /// the tombstone and again in the removal sweep doubled the number
        /// the screen reports (code HOLD on #1850, smaller note).</summary>
        private static void AddKeptLocalEdit(Summary summary, HashSet<string> keptIds,
            string id, string name)
        {
            if (id == null || !keptIds.Add(id)) return;
            summary.KeptLocalEdits.Add(id + " " + (name ?? ""));
        }

        private static string Str(JsonElement el, string name)
        {
            return el.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String
                ? v.GetString()
                : null;
        }

        /// <summary>
        /// A figure the server sent, read the way the server wrote it.
        ///
        /// Invariant, through MoneyText.TryParse, and the group separator is not allowed:
        /// "12.50" is 12.50 on every machine and "1,250.00" is refused rather than read as
        /// 1.2500. The old reader was decimal.TryParse(text, out v) with no culture, so it
        /// used the device's: on a Windows whose decimal separator is a comma (de, fr, ru,
        /// tr) "." is that culture's GROUP separator, and a server-sent "1.234" became 1234
        /// - a ten-for-one price rise nobody typed, on every product in the pull.
        ///
        /// A figure that is PRESENT and cannot be read stops the pull, naming the row and the
        /// column. It does not become null and it never becomes zero: a price written as 0.00
        /// is a product the shop gives away, and it looks to the merchant exactly like the
        /// platform setting the price. An ABSENT figure stays absent (and a JSON null, and a
        /// blank string) - that is the server saying nothing, a different fact from saying
        /// something unreadable.
        /// </summary>
        private static decimal? Dec(JsonElement el, string name, string who)
        {
            if (!el.TryGetProperty(name, out var v)) return null;
            if (v.ValueKind == JsonValueKind.Null) return null;
            if (v.ValueKind == JsonValueKind.Number)
            {
                // A JSON number carries its own value, so no culture reaches it. One too
                // large for a decimal is still a figure this till cannot hold.
                decimal d;
                if (v.TryGetDecimal(out d)) return d;
                throw new PullFigureUnreadable(who, name, v.GetRawText());
            }
            if (v.ValueKind == JsonValueKind.String)
            {
                var text = (v.GetString() ?? "").Trim();
                if (text.Length == 0) return null;
                decimal s;
                if (MoneyText.TryParse(text, out s)) return s;
                throw new PullFigureUnreadable(who, name, text);
            }
            throw new PullFigureUnreadable(who, name, v.GetRawText());
        }

        /// <summary>
        /// A figure that has to be there. products.price is numeric NOT NULL on the server, so
        /// a product row with no readable price is a malformed response, not a cheap product.
        /// </summary>
        private static decimal Money(JsonElement el, string name, string who)
        {
            var value = Dec(el, name, who);
            if (!value.HasValue) throw new PullFigureUnreadable(who, name, "(missing)");
            return value.Value;
        }

        /// <summary>
        /// A figure the server sent that this till cannot read, named so the merchant knows
        /// which row and which column. It stops the pull rather than writing a guess: a stale
        /// catalogue is visible to the shop, a wrong price is not. The caller catches this and
        /// shows the sentence; without a catch it is the generic sync failure, which is the
        /// state this type exists to end.
        /// </summary>
        public sealed class PullFigureUnreadable : Exception
        {
            public PullFigureUnreadable(string who, string field, string value)
                : base(Describe(who, field, value))
            {
                Who = who;
                Field = field;
                Value = value;
            }

            /// <summary>The row the figure belongs to, in the shop's words: "الصنف p-12".</summary>
            public string Who { get; private set; }
            /// <summary>The column, as the server names it: price, stock, balance, opening_float.</summary>
            public string Field { get; private set; }
            /// <summary>What the server actually sent, as text, for the merchant to quote back.</summary>
            public string Value { get; private set; }

            private static string Describe(string who, string field, string value)
            {
                return "المزامنة وقفت: " + who + "، " + FieldArabic(field)
                    + " مش رقم مقروء (" + (value ?? "") + "). البيع شغال بالبيانات القديمة، "
                    + "ومحصلش أي تغيير في الأصناف.";
            }

            private static string FieldArabic(string field)
            {
                if (field == "price") return "السعر";
                if (field == "compare_at_price") return "سعر المقارنة";
                if (field == "stock") return "المخزون";
                if (field == "balance") return "الرصيد";
                if (field == "opening_float") return "عهدة أول الشيفت";
                return field;
            }
        }
    }
}
