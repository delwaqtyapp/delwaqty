using System;
using System.IO;
using System.Text.Json;
using Delwaqty.Pos.Core.Sync;

namespace Delwaqty.Pos.Core.Accounts
{
    /// <summary>
    /// A shop registered at the till with no network, before the platform knows it
    /// exists.
    ///
    /// The id is the account's local scope id (<see cref="LocalDataAdoption.LocalMerchantId"/>),
    /// not a fresh guid. That is deliberate: a standalone buyer already sells into
    /// that scope today, so a shop registered offline inherits the queue it has
    /// instead of leaving it stranded in a second one, and the claim that follows
    /// is the adoption path that already moves files and re-keys local items
    /// (LocalDataAdoption). A second id would need its own adoption before the
    /// first one could run.
    ///
    /// Unclaimed is a fact about the record, not a flag anyone sets: it is true
    /// exactly while no platform shop id has been written into it.
    /// </summary>
    public sealed class LocalShop
    {
        public string Id;
        public string Name;
        public string Type;
        public DateTimeOffset CreatedAtUtc;
        /// <summary>The platform shop this local shop became, or null while unclaimed.</summary>
        public string ClaimedMerchantId;

        public bool Unclaimed { get { return string.IsNullOrEmpty(ClaimedMerchantId); } }
    }

    /// <summary>
    /// The local shop record, kept beside the app's other account files and keyed
    /// to the account that created it (the shape <see cref="CreatedShopStore"/>
    /// already uses).
    ///
    /// What it is not: authorization. It says "this PC registered a shop named X
    /// of type Y", and nothing on the platform is bound by it. The claim is what
    /// binds, it carries the device credential, and the server decides there
    /// whether the claim is allowed - this file cannot grant a shop to anyone.
    ///
    /// Losing it is survivable but not free: the sales in the local scope stay,
    /// and the till would ask for the shop's name again. So the write is
    /// tmp-then-rename, the same as LocalProtector, and a file that cannot be read
    /// is reported as unreadable rather than treated as absent - a shop that
    /// vanished because a byte flipped is worse than one the till admits it cannot
    /// read.
    /// </summary>
    public static class LocalShopStore
    {
        public const string FileName = "local-shop.json";

        /// <summary>Why a claim was refused. Null means it was recorded.</summary>
        public const string ClaimNoShop = "NO_LOCAL_SHOP";
        public const string ClaimNotPlatformId = "NOT_A_PLATFORM_SHOP";
        public const string ClaimAlreadyClaimed = "ALREADY_CLAIMED";

        public static string PathFor(string dataDir)
        {
            return string.IsNullOrWhiteSpace(dataDir) ? null : Path.Combine(dataDir, FileName);
        }

        /// <summary>The id a shop registered on this device runs under.</summary>
        public static string LocalShopId(string userId)
        {
            return LocalDataAdoption.LocalMerchantId(userId);
        }

        /// <summary>True for an id that names a local scope rather than a platform shop.</summary>
        public static bool IsLocalId(string id)
        {
            return id != null && id.StartsWith("local-", StringComparison.Ordinal);
        }

        /// <summary>
        /// Register a shop with no network. The name and type are the ones the front
        /// door collected; the type is checked against the platform's list by the
        /// server at claim time, not here, because there is no server here.
        /// </summary>
        public static LocalShop Create(string dataDir, string userId, string name, string type, DateTimeOffset nowUtc)
        {
            if (string.IsNullOrWhiteSpace(userId)) throw new ArgumentException("userId required");
            if (string.IsNullOrWhiteSpace(name)) throw new ArgumentException("name required");
            if (string.IsNullOrWhiteSpace(type)) throw new ArgumentException("type required");
            var shop = new LocalShop
            {
                Id = LocalShopId(userId),
                Name = name.Trim(),
                Type = type.Trim(),
                CreatedAtUtc = nowUtc,
            };
            Save(dataDir, userId, shop);
            return shop;
        }

        /// <summary>
        /// The local shop for this account, or null when there is none for it. A
        /// record that cannot be read returns null and sets <paramref name="unreadable"/>
        /// so the caller can say so instead of registering a second shop over it.
        /// </summary>
        public static LocalShop Load(string dataDir, string userId, out bool unreadable)
        {
            unreadable = false;
            var path = PathFor(dataDir);
            if (path == null || string.IsNullOrWhiteSpace(userId) || !File.Exists(path)) return null;
            try
            {
                using (var doc = JsonDocument.Parse(File.ReadAllText(path)))
                {
                    if (doc.RootElement.ValueKind != JsonValueKind.Object) { unreadable = true; return null; }
                    var el = doc.RootElement;
                    if (!string.Equals(Str(el, "user_id"), userId, StringComparison.Ordinal)) return null;
                    var id = Str(el, "shop_id");
                    if (string.IsNullOrWhiteSpace(id) || !IsLocalId(id)) { unreadable = true; return null; }
                    var shop = new LocalShop
                    {
                        Id = id,
                        Name = Str(el, "name"),
                        Type = Str(el, "type"),
                        ClaimedMerchantId = Str(el, "claimed_merchant_id"),
                    };
                    DateTimeOffset created;
                    if (el.TryGetProperty("created_at", out var c) && c.ValueKind == JsonValueKind.String &&
                        DateTimeOffset.TryParse(c.GetString(), out created))
                        shop.CreatedAtUtc = created;
                    return shop;
                }
            }
            catch (Exception)
            {
                unreadable = true;
                return null;
            }
        }

        public static LocalShop Load(string dataDir, string userId)
        {
            bool ignored;
            return Load(dataDir, userId, out ignored);
        }

        /// <summary>
        /// Record that this local shop is now the platform shop
        /// <paramref name="merchantId"/>. Refused when there is no local shop, when
        /// the id offered is itself a local one, and when a different platform shop
        /// was already recorded - a claim is the moment a device's queue becomes
        /// real money, so it is written once and never re-pointed from the device.
        /// Claiming the same shop again is not an error: a retried claim after a lost
        /// answer has to succeed.
        /// </summary>
        public static bool TryClaim(string dataDir, string userId, string merchantId, out string reason)
        {
            reason = null;
            var shop = Load(dataDir, userId);
            if (shop == null) { reason = ClaimNoShop; return false; }
            if (string.IsNullOrWhiteSpace(merchantId) || IsLocalId(merchantId))
            {
                reason = ClaimNotPlatformId;
                return false;
            }
            if (!shop.Unclaimed && !string.Equals(shop.ClaimedMerchantId, merchantId, StringComparison.Ordinal))
            {
                reason = ClaimAlreadyClaimed;
                return false;
            }
            shop.ClaimedMerchantId = merchantId;
            Save(dataDir, userId, shop);
            return true;
        }

        /// <summary>Drop the record. The sales in the local scope are untouched.</summary>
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

        private static void Save(string dataDir, string userId, LocalShop shop)
        {
            var path = PathFor(dataDir);
            if (path == null) return;
            Directory.CreateDirectory(dataDir);
            var json = JsonSerializer.Serialize(new
            {
                user_id = userId,
                shop_id = shop.Id,
                name = shop.Name,
                type = shop.Type,
                created_at = shop.CreatedAtUtc,
                claimed_merchant_id = shop.ClaimedMerchantId,
            });
            // Write the replacement, read it back, and only then put it in place
            // (File.Replace, which also keeps the previous file as a .bak). Deleting the
            // live file first would leave a window in which a crash leaves no record at
            // all while the queue it names stays - the same order OfflineStaffAuth uses,
            // for the same reason.
            var tmp = path + ".tmp";
            File.WriteAllText(tmp, json);
            try
            {
                using (JsonDocument.Parse(File.ReadAllText(tmp))) { }
                if (File.Exists(path)) File.Replace(tmp, path, path + ".bak", true);
                else File.Move(tmp, path);
            }
            catch (Exception)
            {
                try { if (File.Exists(tmp)) File.Delete(tmp); } catch (Exception) { }
                throw;
            }
        }

        private static string Str(JsonElement el, string name)
        {
            JsonElement v;
            return el.TryGetProperty(name, out v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
        }
    }
}
