using System;
using System.Collections.Generic;
using System.Text.Json;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sync;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// Retail item entry (إضافة صنف). Products live in the shared products
    /// table; sync_push has no create-product op, so creating is an ONLINE
    /// action over PostgREST (RLS limits writes to the merchant owner — the
    /// signed-in account). Offline selling stays possible through quick
    /// ad-hoc lines (no product id); those sync as client-priced lines.
    /// Barcodes are canonicalized the same way as the server trigger
    /// (migration 400): trim, empty becomes null.
    /// </summary>
    public sealed class ProductCreator
    {
        private readonly SyncClient _client;
        private readonly string _merchantId;
        private readonly bool _localOnly;

        public ProductCreator(SyncClient client, string merchantId, bool localOnly = false)
        {
            _client = client;
            _merchantId = merchantId;
            _localOnly = localOnly;
        }

        /// <summary>
        /// The id the server already has for this barcode, or null. The publish sweep
        /// asks before it creates: a create whose reply was lost has already committed
        /// on the server, and creating again would give the shop two of the same item.
        /// </summary>
        public async Task<string> FindByBarcodeAsync(string barcode)
        {
            var canonical = CanonicalBarcode(barcode);
            if (canonical == null || string.IsNullOrWhiteSpace(_merchantId)) return null;
            // 836: this cannot be a PostgREST read. `authenticated` holds column
            // SELECT on products.id only (556, re-pinned by 757) and PostgreSQL
            // requires column privilege on every column a query references, so
            // filtering on merchant_id and barcode was denied with 42501 before a
            // row came back - a barcoded item created offline could never publish.
            // The lookup is a definer function that scopes the shop to the
            // caller's own identity and returns the id alone.
            var body = JsonSerializer.Serialize(new Dictionary<string, object>
            {
                ["p_merchant_id"] = _merchantId,
                ["p_barcode"] = canonical,
            });
            // No catch: a read that cannot answer must never be read as "no such
            // product". The throw leaves the item local and the next tick asks again.
            var json = await _client.RpcAsync("cashier_find_product_by_barcode", body).ConfigureAwait(false);
            using (var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(json) ? "null" : json))
            {
                return doc.RootElement.ValueKind == JsonValueKind.String
                    ? doc.RootElement.GetString()
                    : null;
            }
        }

        /// <summary>The local id prefix the publish sweep looks for.</summary>
        public const string LocalIdPrefix = "local-";

        /// <summary>True when this id exists only on this device and still needs uploading.</summary>
        public static bool IsLocalId(string id)
        {
            return id != null && id.StartsWith(LocalIdPrefix, StringComparison.Ordinal);
        }

        /// <summary>
        /// Save the item on this device under a local id. The same barcode twice is
        /// refused here, because the server would refuse the second one at publish
        /// time and the shop would only find out later.
        /// </summary>
        private static string SaveLocally(RetailCatalogCache cache, string name, string nameAr,
            decimal price, int stock, string barcode)
        {
            var canonical = CanonicalBarcode(barcode);
            if (cache != null && canonical != null && cache.ByBarcode(canonical) != null)
                throw new InvalidOperationException("duplicate barcode: " + canonical);
            var localId = LocalIdPrefix + Guid.NewGuid().ToString("N");
            if (cache != null)
            {
                cache.Upsert(new RetailProduct
                {
                    Id = localId,
                    Name = string.IsNullOrWhiteSpace(name) ? nameAr.Trim() : name.Trim(),
                    NameAr = nameAr,
                    Price = price,
                    Stock = stock,
                    Barcode = canonical,
                });
            }
            return localId;
        }

        /// <summary>True when this till has no shop at all (a standalone buyer).</summary>
        public bool LocalOnly { get { return _localOnly; } }

        public static string CanonicalBarcode(string barcode)
        {
            var b = (barcode ?? "").Trim(' ', '\t', '\r', '\n');
            return b.Length == 0 ? null : b;
        }

        /// <summary>
        /// True for a failure that says "no server", never for a refusal. A 403,
        /// a duplicate barcode or an expired token is a server answer, and turning
        /// one of those into a local item would hide a real rejection and create a
        /// duplicate the shop only discovers at publish time.
        /// </summary>
        public static bool IsOffline(Exception ex)
        {
            if (ex == null) return false;
            if (ex is System.Net.Http.HttpRequestException) return true;
            if (ex is TaskCanceledException) return true;
            if (ex is System.IO.IOException) return true;
            if (ex is System.Net.Sockets.SocketException) return true;
            return ex.InnerException != null && IsOffline(ex.InnerException);
        }

        /// <summary>
        /// Create a product and upsert it into the local cache. Returns the new id:
        /// a server id, or a "local-" id when the item could only be saved on this
        /// device (a standalone buyer, or a shop's till with no connection). A local
        /// id is sellable at once and is published by the sweep on the first tick
        /// that reaches the server.
        /// </summary>
        public async Task<string> CreateAsync(RetailCatalogCache cache, string name, string nameAr,
            decimal price, int stock, string barcode)
        {
            if (string.IsNullOrWhiteSpace(name) && string.IsNullOrWhiteSpace(nameAr))
                throw new ArgumentException("name required");
            if (price < 0) throw new ArgumentOutOfRangeException("price");
            var body = JsonSerializer.Serialize(new Dictionary<string, object>
            {
                ["merchant_id"] = _merchantId,
                ["name"] = string.IsNullOrWhiteSpace(name) ? nameAr.Trim() : name.Trim(),
                ["name_ar"] = string.IsNullOrWhiteSpace(nameAr) ? null : nameAr.Trim(),
                ["price"] = price,
                ["stock_quantity"] = stock,
                ["barcode"] = CanonicalBarcode(barcode),
                ["is_available"] = true,
            });
            if (_localOnly)
            {
                // Standalone buyer (no merchant yet): the item lives in this
                // device's catalog only. It is never pushed, because there is
                // no shop on the platform to own it until the account becomes
                // a merchant.
                return SaveLocally(cache, name, nameAr, price, stock, barcode);
            }
            string json;
            try
            {
                json = await _client.RestWriteAsync("POST", "products?select=id", body, "return=representation")
                    .ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                // A shop's till with no connection: the cashier is standing at the
                // counter with the item in hand, so the item is created here and
                // sells immediately. The sweep uploads it on the first tick that
                // reaches the server. A server refusal is rethrown untouched.
                if (!IsOffline(ex)) throw;
                return SaveLocally(cache, name, nameAr, price, stock, barcode);
            }
            string id = null;
            using (var doc = JsonDocument.Parse(json))
            {
                if (doc.RootElement.ValueKind == JsonValueKind.Array && doc.RootElement.GetArrayLength() > 0)
                {
                    var el = doc.RootElement[0];
                    id = el.TryGetProperty("id", out var idEl) ? idEl.GetString() : null;
                }
            }
            if (id != null && cache != null)
            {
                cache.Upsert(new RetailProduct
                {
                    Id = id,
                    Name = string.IsNullOrWhiteSpace(name) ? nameAr.Trim() : name.Trim(),
                    NameAr = nameAr,
                    Price = price,
                    Stock = stock,
                    Barcode = CanonicalBarcode(barcode),
                });
            }
            return id;
        }
    }
}
