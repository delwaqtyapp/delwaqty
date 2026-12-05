using System;
using System.IO;
using System.Text.Json;

namespace Delwaqty.Pos.Core.Accounts
{
    /// <summary>
    /// The shop this PC created for the signed-in account, remembered across
    /// launches.
    ///
    /// Why it exists: resolve_my_merchant answers nothing for a provider-role
    /// account whose shop has no approved provider_business_profiles link, and a
    /// cashier shop is created without one. The resolver alone therefore loses the
    /// shop on every restart - the till asks for its name again, and "بعدين" there
    /// leaves it unlinked with every sale staying on the device.
    ///
    /// The stored id is a hint, never an authorization. Whoever reads it back goes
    /// through get_my_merchant_profile, which decides for itself whether this
    /// account may see that shop, so a stale or foreign id resolves to nothing and
    /// is dropped. It is stored against the account id, so a second account on the
    /// same PC never inherits it.
    /// </summary>
    public static class CreatedShopStore
    {
        public const string FileName = "created-shop.json";

        /// <summary>The file this store owns inside the app's data folder, or null.</summary>
        public static string PathFor(string dataDir)
        {
            return string.IsNullOrWhiteSpace(dataDir) ? null : Path.Combine(dataDir, FileName);
        }

        public static void Save(string dataDir, string userId, string shopId)
        {
            var path = PathFor(dataDir);
            if (path == null || string.IsNullOrWhiteSpace(userId) || string.IsNullOrWhiteSpace(shopId)) return;
            try
            {
                File.WriteAllText(path,
                    JsonSerializer.Serialize(new { user_id = userId, shop_id = shopId }));
            }
            catch (Exception)
            {
                // Losing the hint costs one prompt at the next launch, nothing else.
            }
        }

        /// <summary>The remembered shop id in "D" form for this account, or null.</summary>
        public static string Load(string dataDir, string userId)
        {
            var path = PathFor(dataDir);
            if (path == null || string.IsNullOrWhiteSpace(userId) || !File.Exists(path)) return null;
            try
            {
                using (var doc = JsonDocument.Parse(File.ReadAllText(path)))
                {
                    if (doc.RootElement.ValueKind != JsonValueKind.Object) return null;
                    JsonElement u, s;
                    var storedUser = doc.RootElement.TryGetProperty("user_id", out u) ? u.GetString() : null;
                    var shopId = doc.RootElement.TryGetProperty("shop_id", out s) ? s.GetString() : null;
                    if (string.IsNullOrWhiteSpace(shopId) ||
                        !string.Equals(storedUser, userId, StringComparison.Ordinal))
                        return null;
                    Guid parsed;
                    return Guid.TryParse(shopId, out parsed) ? parsed.ToString("D") : null;
                }
            }
            catch (Exception)
            {
                return null;
            }
        }

        /// <summary>Drop the hint: the server answered and would not give this account the shop.</summary>
        public static void Forget(string dataDir)
        {
            var path = PathFor(dataDir);
            if (path == null) return;
            try
            {
                if (File.Exists(path)) File.Delete(path);
            }
            catch (Exception)
            {
            }
        }
    }
}
