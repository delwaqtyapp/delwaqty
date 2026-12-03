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

        public Task<string> Pull(string merchantId, string sinceIso)
        {
            var body = "{\"p_merchant_id\":" + JsonString(merchantId);
            if (sinceIso != null) body += ",\"p_since\":" + JsonString(sinceIso);
            return RpcAsync("cashier_sync_pull", body + "}");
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

        public Task<string> DailyClose(string merchantId, string shiftId, decimal closingCash)
        {
            return RpcAsync("cashier_daily_close",
                "{\"p_merchant_id\":" + JsonString(merchantId) +
                ",\"p_shift_id\":" + JsonString(shiftId) +
                ",\"p_closing_cash\":" + closingCash.ToString(System.Globalization.CultureInfo.InvariantCulture) + DeviceTail() + "}");
        }

        /// <summary>PostgREST read (GET). Returns the raw JSON body.</summary>
        public async Task<string> RestGetAsync(string pathAndQuery)
        {
            using (var req = new HttpRequestMessage(HttpMethod.Get, _baseUrl + "/rest/v1/" + pathAndQuery))
            {
                req.Headers.Add("apikey", _anonKey);
                if (AccessToken != null)
                    req.Headers.Authorization =
                        new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", AccessToken);
                using (var res = await _http.SendAsync(req).ConfigureAwait(false))
                {
                    var text = await res.Content.ReadAsStringAsync().ConfigureAwait(false);
                    if (!res.IsSuccessStatusCode)
                        throw new InvalidOperationException("GET " + pathAndQuery + " failed: " + (int)res.StatusCode + " " + text);
                    return text;
                }
            }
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
