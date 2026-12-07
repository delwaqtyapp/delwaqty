using System;
using System.IO;
using System.Text.Json;

namespace Delwaqty.Pos.Core.Accounts
{
    /// <summary>
    /// Facts about a shop that the platform has no column for, kept on this PC.
    ///
    /// Today there is one: <see cref="IsPharmacy"/>. Pharmacy was purged from
    /// merchants.type by 435 (owner decision 2026-11-24) and 445 rebuilt the constraint
    /// without it; the owner's later ruling is that pharmacy is built inside the cashier,
    /// with the online sale of medicines off until the company is registered. So a pharmacy
    /// is stored on the server as the nearest legal type ('general') and its pharmacy-ness
    /// lives here.
    ///
    /// TWO OBLIGATIONS ARE WRITTEN HERE BECAUSE THIS FLAG IS WHERE THEY WOULD BE FORGOTTEN:
    ///
    /// 1. BACKFILL. When pharmacy is registered and the type comes back to merchants.type,
    ///    the migration that adds it reads this flag to set it: every shop with
    ///    pharmacy = true becomes type 'pharmacy'. Nothing else on the server records the
    ///    fact, so a shop that chose صيدلية at the till is only findable through this file.
    ///
    /// 2. COMMISSION. A pharmacy is currently billed at the general rate, because
    ///    get_commission_rate('merchant', type) looks up 'general'. That is not a wrong
    ///    number today - with pharmacy off there is no pharmacy commission to get right -
    ///    and it is a number to revisit on the day the type returns. Do not "fix" it by
    ///    adding the type: 435 was an owner decision and this file is the way back.
    ///
    /// The file is plain JSON, keyed by shop id, and is not a secret: it says what kind of
    /// shop this is, not who may use it.
    /// </summary>
    public static class ShopFlags
    {
        public const string FileName = "shop-flags.json";

        public static string PathFor(string dataDir)
        {
            return string.IsNullOrWhiteSpace(dataDir) ? null : Path.Combine(dataDir, FileName);
        }

        public static void SavePharmacy(string dataDir, string shopId, bool isPharmacy)
        {
            var path = PathFor(dataDir);
            if (path == null || string.IsNullOrWhiteSpace(shopId)) return;
            try
            {
                var map = LoadAll(path);
                if (isPharmacy) map[shopId] = true;
                else map.Remove(shopId);
                File.WriteAllText(path, JsonSerializer.Serialize(map));
            }
            catch (Exception)
            {
                // A flag that cannot be written costs the pharmacy label on the next
                // launch, not a sale. It must never stop the shop from opening.
            }
        }

        public static bool IsPharmacy(string dataDir, string shopId)
        {
            var path = PathFor(dataDir);
            if (path == null || string.IsNullOrWhiteSpace(shopId) || !File.Exists(path)) return false;
            var map = LoadAll(path);
            return map.ContainsKey(shopId);
        }

        private static System.Collections.Generic.Dictionary<string, bool> LoadAll(string path)
        {
            try
            {
                if (!File.Exists(path)) return new System.Collections.Generic.Dictionary<string, bool>();
                var map = JsonSerializer.Deserialize<System.Collections.Generic.Dictionary<string, bool>>(
                    File.ReadAllText(path));
                return map ?? new System.Collections.Generic.Dictionary<string, bool>();
            }
            catch (Exception)
            {
                // A torn or foreign file reads as "no flags" rather than throwing on a path
                // the till walks at startup.
                return new System.Collections.Generic.Dictionary<string, bool>();
            }
        }
    }
}
