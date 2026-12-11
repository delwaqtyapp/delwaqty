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

        public static string CanonicalBarcode(string barcode)
        {
            var b = (barcode ?? "").Trim(' ', '\t', '\r', '\n');
            return b.Length == 0 ? null : b;
        }

        /// <summary>Create a product and upsert it into the local cache. Returns the new id.</summary>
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
                var localId = "local-" + Guid.NewGuid().ToString("N");
                if (cache != null)
                {
                    cache.Upsert(new RetailProduct
                    {
                        Id = localId,
                        Name = string.IsNullOrWhiteSpace(name) ? nameAr.Trim() : name.Trim(),
                        NameAr = nameAr,
                        Price = price,
                        Stock = stock,
                        Barcode = CanonicalBarcode(barcode),
                    });
                }
                return localId;
            }
            var json = await _client.RestWriteAsync("POST", "products?select=id", body, "return=representation")
                .ConfigureAwait(false);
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

        /// <summary>
        /// Publish a product the till already holds (imported, or created local-only) to the
        /// platform under the shop, carrying every field the till's model holds - the fields
        /// the customer app and the widened pull (1264) read back. The six-field create above
        /// would publish a kg product as a piece at the kg price and force it available; this
        /// one refuses what it cannot carry exactly instead of writing a wrong row:
        /// a fractional stock (products.stock_quantity is an integer until a migration widens
        /// it) and a unit this build does not know both throw, so the item keeps its local id
        /// and the sweep retries it rather than publishing a guess. An untracked stock stays
        /// untracked (null), never a tracked zero. A picture that is a path on this device is
        /// not published - it names a file the platform cannot read; only an http(s) picture
        /// travels. Returns the server id.
        /// </summary>
        public async Task<string> CreateAsync(RetailCatalogCache cache, RetailProduct product)
        {
            if (product == null) throw new ArgumentNullException("product");
            if (_localOnly)
                throw new InvalidOperationException("a local-only till has no shop to publish to");
            if (string.IsNullOrWhiteSpace(product.Name) && string.IsNullOrWhiteSpace(product.NameAr))
                throw new ArgumentException("name required");
            if (product.Price < 0) throw new ArgumentOutOfRangeException("price");
            if (product.Stock.HasValue && product.Stock.Value != decimal.Truncate(product.Stock.Value))
                throw new InvalidOperationException(
                    "stock " + product.Stock.Value + " is fractional and the platform holds whole units");
            var unit = string.IsNullOrWhiteSpace(product.Unit) ? null : product.Unit.Trim().ToLowerInvariant();
            if (unit != null && Array.IndexOf(RetailProduct.KnownUnits, unit) < 0)
                throw new InvalidOperationException("unit \"" + product.Unit + "\" is not one this till can publish");
            var image = product.ImageUrl != null &&
                (product.ImageUrl.StartsWith("https://", StringComparison.OrdinalIgnoreCase) ||
                 product.ImageUrl.StartsWith("http://", StringComparison.OrdinalIgnoreCase))
                ? product.ImageUrl : null;
            var body = JsonSerializer.Serialize(new Dictionary<string, object>
            {
                ["merchant_id"] = _merchantId,
                ["name"] = string.IsNullOrWhiteSpace(product.Name) ? product.NameAr.Trim() : product.Name.Trim(),
                ["name_ar"] = string.IsNullOrWhiteSpace(product.NameAr) ? null : product.NameAr.Trim(),
                ["price"] = product.Price,
                ["stock_quantity"] = product.Stock.HasValue ? (object)(int)product.Stock.Value : null,
                ["barcode"] = CanonicalBarcode(product.Barcode),
                ["sku"] = string.IsNullOrWhiteSpace(product.Sku) ? null : product.Sku.Trim(),
                ["category"] = string.IsNullOrWhiteSpace(product.Category) ? null : product.Category.Trim(),
                ["unit"] = unit ?? "piece",
                ["compare_at_price"] = product.CompareAtPrice,
                ["image_url"] = image,
                ["is_available"] = product.Available,
            });
            var json = await _client.RestWriteAsync("POST", "products?select=id", body, "return=representation")
                .ConfigureAwait(false);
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
                var published = new RetailProduct
                {
                    Id = id,
                    Name = product.Name,
                    NameAr = product.NameAr,
                    Price = product.Price,
                    Stock = product.Stock,
                    Barcode = CanonicalBarcode(product.Barcode),
                    Category = product.Category,
                    Unit = unit,
                    CompareAtPrice = product.CompareAtPrice,
                    ImageUrl = product.ImageUrl,
                    Sku = product.Sku,
                    Available = product.Available,
                };
                cache.Upsert(published);
            }
            return id;
        }
    }
}
