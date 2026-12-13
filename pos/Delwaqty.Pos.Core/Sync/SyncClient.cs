using System;
using System.Net.Http;
using System.Text;
using System.Threading.Tasks;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// The server answered with an error status. Carries the status and the
    /// raw body so a caller can tell a REFUSAL (the server said no, and said
    /// why) from a real connection failure. Derives from
    /// InvalidOperationException so existing handlers keep working.
    /// </summary>
    public sealed class RpcException : InvalidOperationException
    {
        public readonly int StatusCode;
        public readonly string Function;
        public readonly string Body;

        public RpcException(string function, int statusCode, string body, string message)
            : base(message)
        {
            Function = function;
            StatusCode = statusCode;
            Body = body;
        }
    }

    /// <summary>Thin Supabase REST client for the cashier RPCs (migrations 340/341).</summary>
    public sealed class SyncClient
    {
        private readonly HttpClient _http;
        private readonly string _baseUrl;
        private readonly string _anonKey;

        public string AccessToken;

        /// <summary>
        /// The till's server-issued device credential (cashier_register_device). When set it
        /// rides on cashier_sync_push and cashier_daily_close: a staff session is refused
        /// without it (DEVICE_REQUIRED), and the server ignores it on the owner path.
        /// </summary>
        public string DeviceId;
        public string DeviceSecret;

        private string DeviceTail()
        {
            if (string.IsNullOrEmpty(DeviceId) || string.IsNullOrEmpty(DeviceSecret)) return "";
            return ",\"p_device_id\":" + JsonString(DeviceId) + ",\"p_device_secret\":" + JsonString(DeviceSecret);
        }

        public SyncClient(string baseUrl, string anonKey, HttpClient http = null)
        {
            _baseUrl = baseUrl.TrimEnd('/');
            _anonKey = anonKey;
            _http = http ?? new HttpClient();
        }

        public async Task<string> RpcAsync(string fn, string bodyJson)
        {
            using (var req = new HttpRequestMessage(HttpMethod.Post, _baseUrl + "/rest/v1/rpc/" + fn))
            {
                req.Headers.Add("apikey", _anonKey);
                if (AccessToken != null)
                    req.Headers.Authorization =
                        new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", AccessToken);
                req.Content = new StringContent(bodyJson, Encoding.UTF8, "application/json");
                using (var res = await _http.SendAsync(req).ConfigureAwait(false))
                {
                    var text = await res.Content.ReadAsStringAsync().ConfigureAwait(false);
                    if (!res.IsSuccessStatusCode)
                        throw new RpcException(fn, (int)res.StatusCode, text,
                            fn + " failed: " + (int)res.StatusCode + " " + text);
                    return text;
                }
            }
        }

        public Task<string> ValidateLicense(string licenseKey, string deviceId)
        {
            return RpcAsync("cashier_license_validate",
                "{\"p_license_key\":" + JsonString(licenseKey) +
                ",\"p_device_id\":" + JsonString(deviceId) + "}");
        }

        /// <summary>
        /// Activation + platform linking in one call (migration 343): binds the
        /// device to the license on first contact and returns the merchant
        /// profile/config the app needs to set itself up.
        /// </summary>
        public Task<string> DeviceLink(string licenseKey, string deviceId)
        {
            return RpcAsync("cashier_device_link",
                "{\"p_license_key\":" + JsonString(licenseKey) +
                ",\"p_device_id\":" + JsonString(deviceId) + "}");
        }

        public Task<string> PushOps(string merchantId, string opsArrayJson)
        {
            return RpcAsync("cashier_sync_push",
                "{\"p_merchant_id\":" + JsonString(merchantId) + ",\"p_ops\":" + opsArrayJson + DeviceTail() + "}");
        }

        /// <summary>Full pull: no cursors at all (857 keeps this shape for a first run).</summary>
        public Task<string> Pull(string merchantId, string productsSince)
        {
            return Pull(merchantId, productsSince, null, null);
        }

        /// <summary>
        /// 857: the incremental pull. The parameter is p_since, not p_products_since -
        /// that is the name the server has used since the first version of this
        /// function, and renaming it here would break every till already installed.
        /// </summary>
        public Task<string> Pull(string merchantId, string productsSince, string customersSince, long? ledgerAfter)
        {
            var body = "{\"p_merchant_id\":" + JsonString(merchantId);
            if (productsSince != null) body += ",\"p_since\":" + JsonString(productsSince);
            if (customersSince != null) body += ",\"p_customers_since\":" + JsonString(customersSince);
            if (ledgerAfter != null) body += ",\"p_ledger_after\":" +
                ledgerAfter.Value.ToString(System.Globalization.CultureInfo.InvariantCulture);
            return RpcAsync("cashier_sync_pull", body + "}");
        }

        // ---- 856 returns. Online only: the till shows the server's answer before cash leaves the drawer.

        public Task<string> SaleReturnable(string merchantId, string saleRef)
        {
            return RpcAsync("cashier_sale_returnable",
                "{\"p_merchant_id\":" + JsonString(merchantId) + ",\"p_sale_ref\":" + JsonString(saleRef) + "}");
        }

        /// <param name="linesJson">[{"line_index":0,"qty":1}] with each qty as typed, never computed here.</param>
        public Task<string> ReturnSale(string merchantId, string saleRef, string linesJson, string reason, string clientOpId)
        {
            return RpcAsync("cashier_return_sale",
                "{\"p_merchant_id\":" + JsonString(merchantId) + ",\"p_sale_ref\":" + JsonString(saleRef) +
                ",\"p_lines\":" + linesJson + ",\"p_reason\":" + JsonString(reason) +
                ",\"p_client_op_id\":" + JsonString(clientOpId) + "}");
        }

        public Task<string> ReturnUndo(string merchantId, string returnId, string clientOpId)
        {
            return RpcAsync("cashier_return_undo",
                "{\"p_merchant_id\":" + JsonString(merchantId) + ",\"p_return_id\":" + JsonString(returnId) +
                ",\"p_client_op_id\":" + JsonString(clientOpId) + "}");
        }

        public Task<string> ReturnsList(string merchantId)
        {
            return RpcAsync("cashier_returns_list", "{\"p_merchant_id\":" + JsonString(merchantId) + "}");
        }

        // ---- 1375 order-status authority. Online only: the server owns every
        // transition, so the till shows the server's answer before it shows a new state.

        /// <summary>The shop's live platform orders (cashier_orders_list), device tail included.</summary>
        public Task<string> OrdersList(string merchantId)
        {
            return RpcAsync("cashier_orders_list",
                "{\"p_merchant_id\":" + JsonString(merchantId) + DeviceTail() + "}");
        }

        /// <summary>"Order received" -> "preparing" at the till (cashier_start_preparing).</summary>
        public Task<string> StartPreparing(string merchantId, string orderId)
        {
            return RpcAsync("cashier_start_preparing",
                "{\"p_merchant_id\":" + JsonString(merchantId) + ",\"p_order_id\":" + JsonString(orderId) +
                DeviceTail() + "}");
        }

        /// <summary>Scan of the captain's pickup QR starts the delivery (cashier_start_delivery).</summary>
        public Task<string> StartDelivery(string merchantId, string orderId, string token)
        {
            return RpcAsync("cashier_start_delivery",
                "{\"p_merchant_id\":" + JsonString(merchantId) + ",\"p_order_id\":" + JsonString(orderId) +
                ",\"p_token\":" + JsonString((token ?? "").Trim()) + DeviceTail() + "}");
        }

        /// <summary>
        /// Staff roster of this shop (cashier_staff_pull). The server requires a verified
        /// device, so the device id and secret are always sent.
        /// </summary>
        public Task<string> StaffPull(string merchantId, string deviceId, string deviceSecret)
        {
            return RpcAsync("cashier_staff_pull",
                "{\"p_merchant_id\":" + JsonString(merchantId) +
                ",\"p_device_id\":" + JsonString(deviceId) +
                ",\"p_device_secret\":" + JsonString(deviceSecret) + "}");
        }

        /// <summary>Owner only (the role ceiling keeps it off staff): register this PC as a till.</summary>
        public Task<string> RegisterDevice(string merchantId, string name, string branchId)
        {
            var body = "{\"p_merchant_id\":" + JsonString(merchantId) + ",\"p_name\":" + JsonString(name);
            if (!string.IsNullOrEmpty(branchId)) body += ",\"p_branch_id\":" + JsonString(branchId);
            return RpcAsync("cashier_register_device", body + "}");
        }

        public Task<string> DailyClose(string merchantId, string shiftId, decimal closingCash, decimal? openingFloat = null)
        {
            return RpcAsync("cashier_daily_close",
                "{\"p_merchant_id\":" + JsonString(merchantId) +
                ",\"p_shift_id\":" + JsonString(shiftId) +
                ",\"p_closing_cash\":" + closingCash.ToString(System.Globalization.CultureInfo.InvariantCulture) +
                (openingFloat.HasValue
                    ? ",\"p_opening_float\":" + openingFloat.Value.ToString(System.Globalization.CultureInfo.InvariantCulture)
                    : "") +
                DeviceTail() + "}");
        }

        /// <summary>
        /// The receipt profile (669): shop name, phone, address, logo, the owner's name,
        /// the till's own name and the storage path of the shop's own InstaPay QR picture.
        /// Returned only to a live cashier actor of this shop; the device tail rides along
        /// the same way push and close send it.
        /// </summary>
        public Task<string> ReceiptProfile(string merchantId)
        {
            return RpcAsync("cashier_receipt_profile",
                "{\"p_merchant_id\":" + JsonString(merchantId) + DeviceTail() + "}");
        }

        /// <summary>
        /// Owner only: record the storage path of this shop's own InstaPay QR picture
        /// (uploaded to cashier-receipts/&lt;merchant&gt;/). Null removes it.
        /// </summary>
        public Task<string> SetInstapayQr(string merchantId, string path)
        {
            return RpcAsync("cashier_receipt_set_instapay_qr",
                "{\"p_merchant_id\":" + JsonString(merchantId) +
                ",\"p_path\":" + (path == null ? "null" : JsonString(path)) + "}");
        }

        /// <summary>Owner only: switch the app-download QR on the receipt on or off.</summary>
        public Task<string> SetReceiptAppQr(string merchantId, bool enabled)
        {
            return RpcAsync("cashier_receipt_settings_set",
                "{\"p_merchant_id\":" + JsonString(merchantId) +
                ",\"p_app_qr_enabled\":" + (enabled ? "true" : "false") + "}");
        }

        /// <summary>Owner only: choose the receipt header (delwaqty / own / none).</summary>
        public Task<string> SetReceiptLogoMode(string merchantId, string mode)
        {
            return RpcAsync("cashier_receipt_logo_mode_set",
                "{\"p_merchant_id\":" + JsonString(merchantId) +
                ",\"p_mode\":" + JsonString(Delwaqty.Pos.Core.Sales.ReceiptHeader.Normalize(mode)) + "}");
        }

        /// <summary>The project URL this client talks to (used to pin picture hosts).</summary>
        public string BaseUrl { get { return _baseUrl; } }

        /// <summary>
        /// Download an object from a private bucket as this user (the storage read policy
        /// decides). Returns the bytes, or null when the server refuses or the call fails -
        /// the caller keeps its cached copy. Every path segment is escaped, so an odd
        /// character in an object name can never reshape the URL.
        /// </summary>
        public async Task<byte[]> StorageDownloadAsync(string bucket, string path)
        {
            try
            {
                using (var req = new HttpRequestMessage(HttpMethod.Get,
                    _baseUrl + "/storage/v1/object/authenticated/" + Uri.EscapeDataString(bucket) +
                    "/" + EscapePath(path)))
                {
                    req.Headers.Add("apikey", _anonKey);
                    if (AccessToken != null)
                        req.Headers.Authorization =
                            new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", AccessToken);
                    using (var res = await _http.SendAsync(req).ConfigureAwait(false))
                    {
                        if (!res.IsSuccessStatusCode) return null;
                        return await res.Content.ReadAsByteArrayAsync().ConfigureAwait(false);
                    }
                }
            }
            catch { return null; }
        }

        /// <summary>
        /// Upload bytes to a private bucket as this user (the bucket's write policy
        /// decides). Never overwrites: a second attempt with the same path is refused,
        /// which is what keeps a proof picture from being replaced by a later one.
        /// </summary>
        public async Task<bool> StorageUploadAsync(string bucket, string path, byte[] bytes, string contentType)
        {
            try
            {
                using (var req = new HttpRequestMessage(HttpMethod.Post,
                    _baseUrl + "/storage/v1/object/" + Uri.EscapeDataString(bucket) + "/" + EscapePath(path)))
                {
                    req.Headers.Add("apikey", _anonKey);
                    if (AccessToken != null)
                        req.Headers.Authorization =
                            new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", AccessToken);
                    req.Headers.Add("x-upsert", "false");
                    var content = new ByteArrayContent(bytes ?? new byte[0]);
                    content.Headers.ContentType =
                        new System.Net.Http.Headers.MediaTypeHeaderValue(contentType ?? "application/octet-stream");
                    req.Content = content;
                    using (var res = await _http.SendAsync(req).ConfigureAwait(false))
                    {
                        if (res.IsSuccessStatusCode || (int)res.StatusCode == 409) return true;
                        // Storage may answer a duplicate as HTTP 400 with statusCode "409" in
                        // the body. Either way the object is already there from an attempt
                        // whose answer was lost: a success for a picture that never changes.
                        if ((int)res.StatusCode == 400)
                            return IsDuplicateBody(await res.Content.ReadAsStringAsync().ConfigureAwait(false));
                        return false;
                    }
                }
            }
            catch { return false; }
        }

        /// <summary>
        /// Record the transfer reference and the picture on a sale that already synced
        /// (670). True only when the server says it stored them; false leaves the row
        /// pending for the next pass.
        /// </summary>
        public async Task<bool> PaymentProofSet(string merchantId, string opId, string method, decimal amount,
                                                string transferRef, string proofPath, int paymentIndex = 0)
        {
            var body = "{\"p_merchant_id\":" + JsonString(merchantId) +
                       ",\"p_op_id\":" + JsonString(opId) +
                       ",\"p_method\":" + JsonString(method) +
                       ",\"p_amount\":" + amount.ToString(System.Globalization.CultureInfo.InvariantCulture);
            if (!string.IsNullOrWhiteSpace(transferRef)) body += ",\"p_transfer_ref\":" + JsonString(transferRef);
            if (!string.IsNullOrWhiteSpace(proofPath)) body += ",\"p_proof_path\":" + JsonString(proofPath);
            body += ",\"p_payment_index\":" + paymentIndex.ToString(System.Globalization.CultureInfo.InvariantCulture);
            body += DeviceTail() + "}";
            try
            {
                var json = await RpcAsync("cashier_payment_proof_set", body).ConfigureAwait(false);
                using (var doc = System.Text.Json.JsonDocument.Parse(json ?? "{}"))
                {
                    System.Text.Json.JsonElement ok;
                    return doc.RootElement.TryGetProperty("ok", out ok)
                        && ok.ValueKind == System.Text.Json.JsonValueKind.True;
                }
            }
            catch { return false; }
        }

        internal static bool IsDuplicateBody(string body)
        {
            if (string.IsNullOrEmpty(body)) return false;
            try
            {
                using (var doc = System.Text.Json.JsonDocument.Parse(body))
                {
                    System.Text.Json.JsonElement v;
                    if (doc.RootElement.ValueKind == System.Text.Json.JsonValueKind.Object &&
                        doc.RootElement.TryGetProperty("statusCode", out v))
                    {
                        var code = v.ValueKind == System.Text.Json.JsonValueKind.Number
                            ? v.GetInt32().ToString() : (v.GetString() ?? "");
                        if (code == "409") return true;
                    }
                    System.Text.Json.JsonElement e;
                    if (doc.RootElement.ValueKind == System.Text.Json.JsonValueKind.Object &&
                        doc.RootElement.TryGetProperty("error", out e) &&
                        e.ValueKind == System.Text.Json.JsonValueKind.String &&
                        e.GetString().IndexOf("Duplicate", StringComparison.OrdinalIgnoreCase) >= 0) return true;
                }
            }
            catch (System.Text.Json.JsonException) { }
            return false;
        }

        private static string EscapePath(string path)
        {
            if (string.IsNullOrEmpty(path)) return "";
            var parts = path.Split('/');
            for (var i = 0; i < parts.Length; i++) parts[i] = Uri.EscapeDataString(parts[i]);
            return string.Join("/", parts);
        }

        /// <summary>PostgREST insert/update. Returns the representation when prefer is return=representation.</summary>
        public async Task<string> RestWriteAsync(string method, string pathAndQuery, string bodyJson, string prefer)
        {
            using (var req = new HttpRequestMessage(new HttpMethod(method), _baseUrl + "/rest/v1/" + pathAndQuery))
            {
                req.Headers.Add("apikey", _anonKey);
                if (AccessToken != null)
                    req.Headers.Authorization =
                        new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", AccessToken);
                if (prefer != null) req.Headers.Add("Prefer", prefer);
                req.Content = new StringContent(bodyJson, Encoding.UTF8, "application/json");
                using (var res = await _http.SendAsync(req).ConfigureAwait(false))
                {
                    var text = await res.Content.ReadAsStringAsync().ConfigureAwait(false);
                    if (!res.IsSuccessStatusCode)
                        throw new InvalidOperationException(method + " " + pathAndQuery + " failed: " + (int)res.StatusCode + " " + text);
                    return text;
                }
            }
        }

        private static string JsonString(string s)
        {
            return s == null ? "null" : System.Text.Json.JsonSerializer.Serialize(s);
        }
    }
}
