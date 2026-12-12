using System;
using System.Collections.Generic;
using System.Text.Json;

namespace Delwaqty.Pos.Core.Catalog
{
    /// <summary>
    /// The fields a catalogue import wrote on this device and the platform has not
    /// been told about yet, kept as one JSON object on the product row.
    ///
    /// Why this exists: the import writes the till's own catalogue first - a
    /// created row is published by the launch sweep, which clears this record,
    /// and an update to a platform product has no push yet
    /// (pos/docs/catalog-import-apply-contract.md).
    /// Without a record of what the import changed, the next sync pull writes the
    /// server's older values over the shop's imported price/stock/availability,
    /// and a full pull deletes an imported product the server does not return -
    /// the goods vanish silently on the first restart. With the record, a pull
    /// re-applies exactly the fields the import filled in (a blank cell filled
    /// nothing and stays the server's to change) and never removes the row, until
    /// the platform push (the sweep for a created row) clears it.
    /// </summary>
    public static class ImportOverride
    {
        /// <summary>True when the row carries import edits the platform has not seen.</summary>
        public static bool Has(string json)
        {
            return !string.IsNullOrEmpty(json);
        }

        /// <summary>
        /// The override after one more import row: fields the row filled in replace
        /// what an earlier import left, fields it left blank keep the earlier value.
        /// Values are string / decimal / bool / null only.
        /// </summary>
        public static string Merge(string existingJson, IDictionary<string, object> fields)
        {
            var merged = Read(existingJson);
            if (fields != null)
                foreach (var kv in fields) merged[kv.Key] = kv.Value;
            return JsonSerializer.Serialize(merged);
        }

        /// <summary>
        /// One field of an existing override replaced - a manual price change or
        /// stock count on an import-edited product is newer than the import, so
        /// the override must carry the manual value or the next pull would
        /// revert the manual edit back to the imported one. Null in, null out:
        /// a product the import never touched gains no override from this.
        /// </summary>
        public static string WithField(string existingJson, string field, object value)
        {
            if (!Has(existingJson)) return null;
            return Merge(existingJson, new Dictionary<string, object> { { field, value } });
        }

        /// <summary>
        /// The override after a sale moved the local balance: when the import
        /// recorded a stock, that record must move with the sale, in the same
        /// transaction, or the next pull re-applies the imported stock over
        /// the post-sale balance and the goods sold walk back onto the shelf
        /// silently, pull after pull (code HOLD on #1850). An override that
        /// recorded no stock (a price-only import) gains none here: that
        /// balance is still the server's to move, and freezing it locally
        /// would revert every later restock. No override in, null out; a
        /// corrupt override comes back untouched rather than rewritten.
        /// </summary>
        public static string WithStockAfterSale(string existingJson, decimal stockAfterSale)
        {
            if (!Has(existingJson)) return null;
            var fields = Read(existingJson);
            if (!fields.ContainsKey("stock")) return existingJson;
            fields["stock"] = stockAfterSale;
            return JsonSerializer.Serialize(fields);
        }

        /// <summary>
        /// Write the override's fields over a product a pull just built from the
        /// server's row. Returns true when the server row disagreed with the
        /// import on at least one field - i.e. the pull would have reverted an
        /// imported edit had this not run. A corrupt override applies nothing
        /// (the row itself is still protected from removal by <see cref="Has"/>).
        /// </summary>
        public static bool ApplyTo(RetailProduct product, string json)
        {
            if (product == null || !Has(json)) return false;
            var fields = Read(json);
            var changed = false;
            foreach (var kv in fields)
            {
                switch (kv.Key)
                {
                    case "name": changed |= Set(ref product.Name, kv.Value as string); break;
                    case "name_ar": changed |= Set(ref product.NameAr, kv.Value as string); break;
                    case "category": changed |= Set(ref product.Category, kv.Value as string); break;
                    case "unit": changed |= Set(ref product.Unit, kv.Value as string); break;
                    case "barcode": changed |= Set(ref product.Barcode, kv.Value as string); break;
                    case "sku": changed |= Set(ref product.Sku, kv.Value as string); break;
                    case "image_url": changed |= Set(ref product.ImageUrl, kv.Value as string); break;
                    case "price":
                        if (kv.Value is decimal && product.Price != (decimal)kv.Value)
                        { product.Price = (decimal)kv.Value; changed = true; }
                        break;
                    case "compare_at_price":
                        changed |= Set(ref product.CompareAtPrice, kv.Value as decimal?); break;
                    case "stock":
                        changed |= Set(ref product.Stock, kv.Value as decimal?); break;
                    case "available":
                        if (kv.Value is bool && product.Available != (bool)kv.Value)
                        { product.Available = (bool)kv.Value; changed = true; }
                        break;
                    case "is_medicine":
                        if (kv.Value is bool && product.IsMedicine != (bool)kv.Value)
                        { product.IsMedicine = (bool)kv.Value; changed = true; }
                        break;
                }
            }
            return changed;
        }

        private static bool Set(ref string target, string value)
        {
            if (string.Equals(target, value, StringComparison.Ordinal)) return false;
            target = value;
            return true;
        }

        private static bool Set(ref decimal? target, decimal? value)
        {
            if (target == value) return false;
            target = value;
            return true;
        }

        private static Dictionary<string, object> Read(string json)
        {
            var fields = new Dictionary<string, object>();
            if (!Has(json)) return fields;
            try
            {
                using (var doc = JsonDocument.Parse(json))
                {
                    if (doc.RootElement.ValueKind != JsonValueKind.Object) return fields;
                    foreach (var prop in doc.RootElement.EnumerateObject())
                    {
                        switch (prop.Value.ValueKind)
                        {
                            case JsonValueKind.String:
                                fields[prop.Name] = prop.Value.GetString(); break;
                            case JsonValueKind.Number:
                                decimal d;
                                if (prop.Value.TryGetDecimal(out d)) fields[prop.Name] = d;
                                break;
                            case JsonValueKind.True: fields[prop.Name] = true; break;
                            case JsonValueKind.False: fields[prop.Name] = false; break;
                            case JsonValueKind.Null: fields[prop.Name] = null; break;
                        }
                    }
                }
            }
            catch (JsonException)
            {
                // Corrupt local record: protect the row, apply nothing, never
                // fail the whole pull over one product's override.
                return new Dictionary<string, object>();
            }
            return fields;
        }
    }
}
