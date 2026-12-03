using System;
using System.IO;
using System.Text;
using System.Text.Json;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// What the paper needs that the till does not already know: the shop's name,
    /// phone, address and logo, the owner's name, and the storage path of the shop's
    /// OWN InstaPay QR picture - uploaded by that merchant from his own InstaPay app.
    /// Fetched once from cashier_receipt_profile (669) and cached in the data root, so
    /// a receipt prints with no connection.
    ///
    /// The till never builds a QR and never guesses a payload: it prints the merchant's
    /// picture as it is. Only that shop's cashier actors can read it.
    /// </summary>
    public sealed class ReceiptProfile
    {
        public const string FileName = "receipt-profile.json";

        public string StoreName;
        public string StorePhone;
        public string StoreAddress;
        public string LogoUrl;
        public string OwnerName;
        /// <summary>Storage path of the shop's own InstaPay QR picture, or null.</summary>
        public string InstaPayQrPath;
        /// <summary>The till this cache was fetched on, as the server names it.</summary>
        public string DeviceName;
        public bool AppQrEnabled;
        /// <summary>The receipt header: delwaqty, own or none (671); null = not chosen (auto).</summary>
        public string LogoMode;

        public static string PathFor(string dataRoot)
        {
            return Path.Combine(dataRoot, FileName);
        }

        /// <summary>Reads the cached profile. Null when there is none or it is unreadable.</summary>
        public static ReceiptProfile Load(string dataRoot)
        {
            try
            {
                if (string.IsNullOrEmpty(dataRoot)) return null;
                var path = PathFor(dataRoot);
                if (!File.Exists(path)) return null;
                return Parse(File.ReadAllText(path));
            }
            catch { return null; }
        }

        /// <summary>Stores the profile. Returns null on success, a message on failure.</summary>
        public string Save(string dataRoot)
        {
            try
            {
                if (string.IsNullOrEmpty(dataRoot)) return "لا يوجد مجلد بيانات محدد.";
                Directory.CreateDirectory(dataRoot);
                var path = PathFor(dataRoot);
                var tmp = path + ".tmp";
                File.WriteAllText(tmp, ToJson(), new UTF8Encoding(false));
                if (File.Exists(path)) File.Delete(path);
                File.Move(tmp, path);
                return null;
            }
            catch (Exception ex) { return ex.Message; }
        }

        public string ToJson()
        {
            return JsonSerializer.Serialize(new
            {
                store_name = StoreName,
                store_phone = StorePhone,
                store_address = StoreAddress,
                logo_url = LogoUrl,
                owner_name = OwnerName,
                instapay_qr_path = InstaPayQrPath,
                device_name = DeviceName,
                app_qr_enabled = AppQrEnabled,
                logo_mode = LogoMode,
            });
        }

        /// <summary>
        /// Parses the server's answer (or the cached copy). Never throws: a body this
        /// build cannot read yields null, and the caller keeps what it had.
        /// </summary>
        public static ReceiptProfile Parse(string json)
        {
            if (string.IsNullOrWhiteSpace(json)) return null;
            try
            {
                using (var doc = JsonDocument.Parse(json))
                {
                    var root = doc.RootElement;
                    if (root.ValueKind != JsonValueKind.Object) return null;
                    var ok = root.TryGetProperty("ok", out var okEl);
                    if (ok && okEl.ValueKind == JsonValueKind.False) return null;
                    return new ReceiptProfile
                    {
                        StoreName = Str(root, "store_name"),
                        StorePhone = Str(root, "store_phone"),
                        StoreAddress = Str(root, "store_address"),
                        LogoUrl = Str(root, "logo_url"),
                        OwnerName = Str(root, "owner_name"),
                        InstaPayQrPath = Str(root, "instapay_qr_path"),
                        DeviceName = Str(root, "device_name"),
                        AppQrEnabled = Bool(root, "app_qr_enabled"),
                        LogoMode = ReceiptHeader.Chosen(Str(root, "logo_mode")),
                    };
                }
            }
            catch { return null; }
        }

        private static string Str(JsonElement root, string name)
        {
            JsonElement el;
            if (!root.TryGetProperty(name, out el) || el.ValueKind != JsonValueKind.String) return null;
            var s = el.GetString();
            return string.IsNullOrWhiteSpace(s) ? null : s.Trim();
        }

        private static bool Bool(JsonElement root, string name)
        {
            JsonElement el;
            return root.TryGetProperty(name, out el) && el.ValueKind == JsonValueKind.True;
        }
    }
}
