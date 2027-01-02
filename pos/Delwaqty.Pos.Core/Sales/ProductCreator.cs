using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text.Json;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sync;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// A publish refusal that retrying cannot fix: the item itself must change
    /// (or, for medicine, must not be published at all). The message is the
    /// merchant's sentence - Arabic, naming the problem and what to do - because
    /// the publish sweep shows it to the merchant as-is. Anything that is NOT
    /// this type (connection, timeout, server) is retryable and its technical
    /// message never reaches the merchant.
    /// </summary>
    public sealed class PublishRefusalException : InvalidOperationException
    {
        public PublishRefusalException(string merchantMessage) : base(merchantMessage) { }
    }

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
        /// Whether this shop's pharmacy license proof is currently approved
        /// (1355). Null, a throwing provider, or a local-only till (no shop
        /// on the platform, so no proof can exist) all mean not licensed.
        /// The server trigger is the authority; this only refuses early, in
        /// Arabic, instead of after a round trip.
        /// </summary>
        public Func<bool> PharmacyLicensedProvider { get; set; }

        private bool PharmacyLicensed()
        {
            if (_localOnly) return false;
            try { return PharmacyLicensedProvider != null && PharmacyLicensedProvider(); }
            catch { return false; }
        }

        public static string CanonicalBarcode(string barcode)
        {
            var b = (barcode ?? "").Trim(' ', '\t', '\r', '\n');
            return b.Length == 0 ? null : b;
        }

        /// <summary>Create a product and upsert it into the local cache. Returns the new id.</summary>
        /// <remarks>
        /// <paramref name="stock"/> is nullable on purpose: null means nobody counted this item,
        /// and products.stock_quantity NULL is what the schema defines as untracked - always
        /// sellable, never decremented. A tracked zero is the opposite, an item the till refuses
        /// to sell, so a caller with no count must not be made to invent one.
        /// </remarks>
        public async Task<string> CreateAsync(RetailCatalogCache cache, string name, string nameAr,
            decimal price, decimal? stock, string barcode, bool declaredMedicine = false,
            string unit = null)
        {
            // Resolved once: the body, the local branch and the cached row all carry this same value.
            // Caching the row without it was the two-doors defect one level down - the POST said litre,
            // the till's own copy said nothing, and the slip fell back to the kilo label until the next
            // pull overwrote the row.
            var unitValue = string.IsNullOrWhiteSpace(unit) ? "piece" : unit.Trim().ToLowerInvariant();
            // A medicine never enters the catalogue as a generic product.
            // A licensed pharmacy enters it as medicine, flagged, and the
            // server trigger holds the same line.
            var licensed = PharmacyLicensed();
            MedicineGate.RefuseIfMedicine(declaredMedicine, licensed, name, nameAr);
            var isMedicine = declaredMedicine ||
                MedicineGate.NameDeclaresMedicine(name) ||
                MedicineGate.NameDeclaresMedicine(nameAr);
            if (string.IsNullOrWhiteSpace(name) && string.IsNullOrWhiteSpace(nameAr))
                throw new ArgumentException("name required");
            if (price < 0) throw new ArgumentOutOfRangeException("price");
            var body = JsonSerializer.Serialize(new Dictionary<string, object>
            {
                ["merchant_id"] = _merchantId,
                ["name"] = string.IsNullOrWhiteSpace(name) ? nameAr.Trim() : name.Trim(),
                ["name_ar"] = string.IsNullOrWhiteSpace(nameAr) ? null : nameAr.Trim(),
                ["price"] = price,
                // A whole count goes as an integer, so this build writes the same JSON it always
                // did to a stock_quantity that is still an integer column; a fractional count
                // (a numeric column, once it is one) goes as the number it is. Null stays null.
                ["stock_quantity"] = StockJson(stock),
                // The unit the merchant picked, or the column default. Without this the catalogue
                // door could only ever create pieces, so a shop that sells by weight had to import
                // its catalogue to say so - the two doors disagreeing again, one level down.
                ["unit"] = unitValue,
                ["barcode"] = CanonicalBarcode(barcode),
                ["is_available"] = true,
                ["is_medicine"] = isMedicine,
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
                        Unit = unitValue,
                        IsMedicine = isMedicine,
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
                    Unit = unitValue,
                    IsMedicine = isMedicine,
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
                throw new PublishRefusalException(
                    "الكاشير ده لسه من غير متجر على المنصة، فالصنف مش هيتنشر. " +
                    "هو شغال على الكاشير، وهيتنشر بعد ما يبقى فيه متجر.");
            if (string.IsNullOrWhiteSpace(product.Name) && string.IsNullOrWhiteSpace(product.NameAr))
                throw new PublishRefusalException(
                    "الصنف مالوش اسم — اكتب له اسم وعدّله، وبعدها هيتنشر للمنصة.");
            if (product.Price < 0)
                throw new PublishRefusalException(
                    "سعر الصنف سالب (" + Num(product.Price) + " جنيه) — عدّل السعر لرقم صفر أو أكتر.");
            // products.price / compare_at_price are numeric(10,2): a third decimal
            // would be rounded by the column silently, and a bigger figure refused
            // by the server with no word reaching the merchant. Refuse both here,
            // by name, so the item stays local and the sweep can report it.
            if (product.Price != decimal.Round(product.Price, 2) || product.Price > 99999999.99m)
                throw new PublishRefusalException(
                    "سعر الصنف (" + Num(product.Price) + " جنيه) مش صالح للنشر — " +
                    "عدّله لسعر برقمين عشريين بالكتير وما يزيدش عن 99999999.99 جنيه.");
            if (product.CompareAtPrice.HasValue &&
                (product.CompareAtPrice.Value < 0 ||
                 product.CompareAtPrice.Value != decimal.Round(product.CompareAtPrice.Value, 2) ||
                 product.CompareAtPrice.Value > 99999999.99m))
                throw new PublishRefusalException(
                    "سعر قبل الخصم (" + Num(product.CompareAtPrice.Value) + " جنيه) مش صالح للنشر — " +
                    "عدّله لسعر برقمين عشريين بالكتير وما يزيدش عن 99999999.99 جنيه، أو شيله.");
            // Medicine must not reach the customer app until the company is
            // registered (owner rule), and since 2026-12-12 it may sit in a
            // licensed pharmacy's own catalogue: the server keeps medicine
            // rows out of every customer read and refuses them on orders
            // (1355), so publishing one for a licensed shop puts it on the
            // till and nowhere else. Without the license proof the publish
            // refusal stands, and the till refuses the same item too — by
            // name at AddLine, and by category through the declaration the
            // search row carries — so no sentence here may claim it still
            // sells at the till. The refusal is a PublishRefusalException,
            // not MedicineSaleRefusedException: the sweep treats only this
            // type as final and named (NeedsItemFix) and anything else as
            // retryable, so a plain refusal would be retried silently on
            // every launch instead of reported to the merchant once, by name.
            var licensed = PharmacyLicensed();
            var isMedicine = IsMedicineProduct(product);
            if (!licensed && (MedicineGate.NameDeclaresMedicine(product.Name) ||
                MedicineGate.NameDeclaresMedicine(product.NameAr)))
                throw new PublishRefusalException(
                    "صنف أدوية (اسمه «" +
                    (string.IsNullOrWhiteSpace(product.NameAr)
                        ? product.Name.Trim() : product.NameAr.Trim()) +
                    "»): بيع الأدوية لعملاء التطبيق موقوف لحد تسجيل الشركة، " +
                    "فالصنف ده مش هيتنشر للمنصة، ومش هيتباع من الكاشير بالاسم ده كمان " +
                    "لحد ما يبقى فيه إثبات ترخيص صيدلية معتمد على الخادم. " +
                    "لو الاسم غلط عدّله وهيتنشر.");
            if (!licensed && IsMedicineCategory(product.Category))
                throw new PublishRefusalException(
                    "صنف أدوية (تصنيفه «" + product.Category.Trim() + "»): بيع الأدوية لعملاء التطبيق " +
                    "موقوف لحد تسجيل الشركة، فالصنف ده مش هيتنشر للمنصة، ومش هيتباع من الكاشير كمان " +
                    "لحد ما يبقى فيه إثبات ترخيص صيدلية معتمد على الخادم. " +
                    "ولو تصنيفه غلط عدّل التصنيف وهيتنشر.");
            // The flag alone refuses too: isMedicine above includes
            // product.IsMedicine and is posted, so a flagged medicine
            // with a plain name and category (a licensed publish that
            // failed mid-flight, then the license was revoked) would
            // otherwise be POSTed with is_medicine=true, refused by the
            // server trigger, and retried silently on every launch -
            // exactly what PublishRefusalException exists to prevent.
            if (!licensed && product.IsMedicine)
                throw new PublishRefusalException(
                    "صنف أدوية (معلّم كدواء على الكاشير، اسمه «" +
                    (string.IsNullOrWhiteSpace(product.NameAr)
                        ? product.Name.Trim() : product.NameAr.Trim()) +
                    "»): بيع الأدوية لعملاء التطبيق موقوف لحد تسجيل الشركة، " +
                    "فالصنف ده مش هيتنشر للمنصة، ومش هيتباع من الكاشير كمان " +
                    "لحد ما يبقى فيه إثبات ترخيص صيدلية معتمد على الخادم.");
            if (product.Stock.HasValue && product.Stock.Value < 0)
                throw new PublishRefusalException(
                    "مخزون الصنف سالب (" + Num(product.Stock.Value) + ") — " +
                    "عدّل كمية المخزون لرقم صفر أو أكتر.");
            // products.stock_quantity is numeric(12,3) since 1423: three decimals, and the whole part
            // has nine digits. A bigger figure is refused by the server with no word reaching the
            // merchant, so it is refused here by name.
            if (product.Stock.HasValue && product.Stock.Value > 999999999.999m)
                throw new PublishRefusalException(
                    "مخزون الصنف (" + Num(product.Stock.Value) + ") أكبر من اللى المنصة تقدر تسجله — " +
                    "قلّل الكمية أو قسّم الصنف على أكتر من صنف.");
            // A fraction is refused only where the unit cannot carry one. This used to refuse every
            // fraction, from the days when the column was an integer: the same shelf then took 2.5 kg
            // through the import and refused it through the catalogue, which is the two-doors defect
            // this whole change is about. The rule is the import's rule (CatalogImportRunner refuses a
            // fraction on a piece unit and accepts it on kg/g/litre), stated here for the publish path.
            var stockUnit = string.IsNullOrWhiteSpace(product.Unit)
                ? "piece" : product.Unit.Trim().ToLowerInvariant();
            if (product.Stock.HasValue && product.Stock.Value != decimal.Truncate(product.Stock.Value)
                && !IsMeasuredUnit(stockUnit))
                throw new PublishRefusalException(
                    "مخزون الصنف فيه كسر (" + Num(product.Stock.Value) + ")، ووحدة بيعه «" + stockUnit +
                    "» بتتسجل أعداد صحيحة بس — عدّل المخزون لعدد صحيح، أو غيّر وحدة الصنف لكيلو أو جرام أو لتر.");
            var unit = string.IsNullOrWhiteSpace(product.Unit) ? null : product.Unit.Trim().ToLowerInvariant();
            if (unit != null && Array.IndexOf(RetailProduct.KnownUnits, unit) < 0)
                throw new PublishRefusalException(
                    "وحدة بيع الصنف («" + product.Unit.Trim() + "») مش معروفة للمنصة — " +
                    "عدّل الصنف واختار وحدة معروفة: قطعة أو كيلو أو جرام أو لتر أو عبوة.");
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
                // The decimal goes as itself. This cast to int was the client half of the integer
                // column: with the column numeric(12,3) it silently turned 2.5 kg into 2.
                ["stock_quantity"] = StockJson(product.Stock),
                ["barcode"] = CanonicalBarcode(product.Barcode),
                ["sku"] = string.IsNullOrWhiteSpace(product.Sku) ? null : product.Sku.Trim(),
                ["category"] = string.IsNullOrWhiteSpace(product.Category) ? null : product.Category.Trim(),
                ["unit"] = unit ?? "piece",
                ["compare_at_price"] = product.CompareAtPrice,
                ["image_url"] = image,
                ["is_available"] = product.Available,
                ["is_medicine"] = isMedicine,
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
                    IsMedicine = isMedicine,
                };
                cache.Upsert(published);
            }
            return id;
        }

        /// <summary>
        /// Units whose stock is a measured amount rather than a count. The import's rule, and the
        /// reason it is a named predicate rather than a second list of strings at the call site.
        /// </summary>
        public static bool IsMeasuredUnit(string unit)
        {
            return unit == "kg" || unit == "g" || unit == "litre";
        }

        /// <summary>The stock value as the body carries it: null untracked, a whole number as an
        /// integer, a fraction as itself. One place, so the local branch and the POST agree.</summary>
        private static object StockJson(decimal? stock)
        {
            if (!stock.HasValue) return null;
            var v = stock.Value;
            return v == decimal.Truncate(v) ? (object)(int)v : (object)v;
        }

        // Merchant-facing numbers: plain digits with a dot, whatever the till's locale.
        private static string Num(decimal value)
        {
            return value.ToString(CultureInfo.InvariantCulture);
        }

        /// <summary>Category text that names medicine, in either language the file may use.</summary>
        public static bool IsMedicineCategory(string category)
        {
            if (string.IsNullOrWhiteSpace(category)) return false;
            // Same normalization as the name gate, so «ادويه»/«صيدليه» as a
            // category cannot walk past where «أدوية»/«صيدلية» is refused.
            var c = MedicineGate.Normalize(category);
            string[] words = { "صيدل", "ادويه", "دواء", "روشته",
                               "pharmacy", "medicine", "medicines", "drug", "drugs" };
            foreach (var w in words) if (c.Contains(w)) return true;
            return false;
        }

        /// <summary>
        /// Whether a catalogue product counts as medicine at the till: the
        /// server flag, a name in either language that declares medicine
        /// (brand names included), or a medicine category — the same arm
        /// the publish door above and the import door read. The search row
        /// carries this as the sale line's declaration, so a brand-named
        /// product whose Arabic display name is generic ("Panadol Extra"
        /// shown as مسكن عام) is refused at the till too: deriving the
        /// row from the flag and category alone let the English name fall
        /// away with the display name, and AddLine never saw it.
        /// </summary>
        public static bool IsMedicineProduct(RetailProduct product)
        {
            if (product == null) return false;
            return product.IsMedicine ||
                MedicineGate.NameDeclaresMedicine(product.Name) ||
                MedicineGate.NameDeclaresMedicine(product.NameAr) ||
                IsMedicineCategory(product.Category);
        }
    }
}
