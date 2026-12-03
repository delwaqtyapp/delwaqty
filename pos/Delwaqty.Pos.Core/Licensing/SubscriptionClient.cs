using System;
using System.Collections.Generic;
using System.Text.Json;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Sync;
using Delwaqty.Pos.Core.Time;

namespace Delwaqty.Pos.Core.Licensing
{
    /// <summary>One row of the server-held plan catalog (migration 624).</summary>
    public sealed class CashierPlan
    {
        public string Plan;
        public string LabelAr;
        public int? Months;            // null = lifetime
        /// <summary>null = the owner has not set this price yet: show "السعر قريبا".</summary>
        public decimal? PriceEgp;

        public bool IsLifetime { get { return !Months.HasValue; } }
        public bool HasPrice { get { return PriceEgp.HasValue; } }
    }

    /// <summary>cashier_plan_catalog(): prices and policy, readable before sign-in.</summary>
    public sealed class CashierCatalog
    {
        public readonly List<CashierPlan> Plans = new List<CashierPlan>();
        public readonly Dictionary<string, string> Config = new Dictionary<string, string>();
        public DateTimeOffset? ServerNow;

        public string SupportWhatsApp { get { return ConfigValue("support_whatsapp"); } }
        public int SyncEveryDays { get { return ConfigInt("sync_every_days", 3); } }
        public int OfflineHardStopDays { get { return ConfigInt("offline_hard_stop_days", 5); } }
        public int RenewGraceDays { get { return ConfigInt("renew_grace_days", 3); } }
        /// <summary>How many days before expiry the cashier starts asking the customer to renew.</summary>
        public int RenewBannerDays { get { return ConfigInt("renew_banner_days", 7); } }
        public int LifetimeFreeSupportMonths { get { return ConfigInt("lifetime_free_support_months", 12); } }
        public int SupportFeeEgpMonth { get { return ConfigInt("support_fee_egp_month", 30); } }

        public string ConfigValue(string key)
        {
            string v;
            return Config.TryGetValue(key, out v) ? v : null;
        }

        public int ConfigInt(string key, int fallback)
        {
            int n;
            var v = ConfigValue(key);
            return v != null && int.TryParse(v, out n) ? n : fallback;
        }

        /// <summary>The value, or null when the server did not send it (so a caller can tell "unset" from "0").</summary>
        public int? ConfigIntOrNull(string key)
        {
            int n;
            var v = ConfigValue(key);
            return v != null && int.TryParse(v, out n) ? (int?)n : null;
        }

        public CashierPlan Find(string plan)
        {
            foreach (var p in Plans) if (string.Equals(p.Plan, plan, StringComparison.OrdinalIgnoreCase)) return p;
            return null;
        }
    }

    /// <summary>cashier_my_subscription(): what the settings screen and the guard use.</summary>
    public sealed class SubscriptionInfo
    {
        /// <summary>none | active | owner_exempt</summary>
        public string Status;
        public string Plan;
        public DateTimeOffset? ExpiresAt;
        public bool Lifetime;
        public DateTimeOffset? SupportUntil;
        public int? DaysLeft;
        public DateTimeOffset? ServerNow;

        /// <summary>
        /// The status with surrounding whitespace removed. Compared everywhere
        /// through this: a stray space must never turn a definite "no" into an
        /// unknown status, because unknown fails open.
        /// </summary>
        public string NormalizedStatus { get { return Status == null ? null : Status.Trim(); } }

        public bool IsOwnerExempt { get { return string.Equals(NormalizedStatus, "owner_exempt", StringComparison.OrdinalIgnoreCase); } }
        public bool IsActive { get { return string.Equals(NormalizedStatus, "active", StringComparison.OrdinalIgnoreCase); } }
        public bool IsNone { get { return string.Equals(NormalizedStatus, "none", StringComparison.OrdinalIgnoreCase); } }

        /// <summary>
        /// Statuses that are a definite no from the server. Anything outside
        /// this list and outside the two entitled statuses is an answer the
        /// client cannot interpret, and is treated like a failed read.
        /// </summary>
        private static readonly string[] DeniedStatuses =
            { "none", "expired", "suspended", "revoked", "cancelled", "canceled", "inactive", "blocked" };

        /// <summary>True only for a status that means "no subscription": never for an unknown one.</summary>
        public bool IsDenied
        {
            get
            {
                var status = NormalizedStatus;
                if (string.IsNullOrEmpty(status)) return false;
                foreach (var d in DeniedStatuses)
                    if (string.Equals(status, d, StringComparison.OrdinalIgnoreCase)) return true;
                return false;
            }
        }

        /// <summary>Owner exemption and an active subscription both let the app open.</summary>
        public bool Entitled { get { return IsOwnerExempt || IsActive; } }
    }

    /// <summary>
    /// Who an owner-panel identifier resolves to (626). The panel shows this
    /// before it grants anything: activation by phone does not require a
    /// verified number, so a mistyped number must be visible before it
    /// licenses the wrong person.
    /// </summary>
    public sealed class OwnerAccount
    {
        public bool Ok;
        /// <summary>OWNER_ONLY | USER_NOT_FOUND | AMBIGUOUS_IDENTIFIER | IDENTIFIER_REQUIRED | NETWORK</summary>
        public string Reason;
        public string UserId;
        public string FullName;
        public string Email;
        public string Username;
        public string Phone;
        public string Role;
        public string AccountStatus;
        public bool OwnerExempt;
        public bool Lifetime;
        public string Plan;
        public DateTimeOffset? ExpiresAt;
        public readonly List<string> Shops = new List<string>();
        public string Error;
    }

    /// <summary>Result of cashier_redeem_code / cashier_owner_create_code / cashier_owner_activate.</summary>
    public sealed class ActivationResult
    {
        public bool Ok;
        /// <summary>UNKNOWN_CODE | CODE_REVOKED | CODE_USED | CODE_EXPIRED | TOO_MANY_ATTEMPTS | OWNER_ONLY | ...</summary>
        public string Reason;
        public string Plan;
        public int? Months;
        public DateTimeOffset? ExpiresAt;
        public DateTimeOffset? SupportUntil;
        public bool AlreadyLifetime;
        public int ShopsCovered;
        /// <summary>Only ever set by the owner's create-code call; never stored server-side.</summary>
        public string Code;
        public string Error;
    }

    /// <summary>
    /// The cashier's account/subscription surface (migration 624) over the
    /// existing Supabase RPC client. Every call needs the caller's access
    /// token on the SyncClient; the catalog and the server clock work with
    /// the anon key alone.
    ///
    /// Prices and policy ALWAYS come from the server: nothing here carries a
    /// hardcoded price, and a plan whose price is unset stays null so the UI
    /// can show "السعر قريبا".
    /// </summary>
    public sealed class SubscriptionClient
    {
        private readonly SyncClient _rpc;

        public SubscriptionClient(SyncClient rpc)
        {
            if (rpc == null) throw new ArgumentNullException("rpc");
            _rpc = rpc;
        }

        public async Task<CashierCatalog> FetchCatalogAsync()
        {
            var json = await _rpc.RpcAsync("cashier_plan_catalog", "{}").ConfigureAwait(false);
            var catalog = new CashierCatalog();
            using (var doc = JsonDocument.Parse(json))
            {
                var root = doc.RootElement;
                JsonElement plans;
                if (root.TryGetProperty("plans", out plans) && plans.ValueKind == JsonValueKind.Array)
                {
                    foreach (var p in plans.EnumerateArray())
                    {
                        catalog.Plans.Add(new CashierPlan
                        {
                            Plan = Str(p, "plan"),
                            LabelAr = Str(p, "label_ar"),
                            Months = Int(p, "months"),
                            PriceEgp = Dec(p, "price_egp"),
                        });
                    }
                }
                JsonElement config;
                if (root.TryGetProperty("config", out config) && config.ValueKind == JsonValueKind.Object)
                {
                    foreach (var c in config.EnumerateObject())
                        if (c.Value.ValueKind == JsonValueKind.String)
                            catalog.Config[c.Name] = c.Value.GetString();
                }
                catalog.ServerNow = Date(root, "server_now");
            }
            return catalog;
        }

        /// <summary>Server time alone: the anti-crack anchor.</summary>
        public async Task<DateTimeOffset> FetchServerTimeAsync()
        {
            var json = await _rpc.RpcAsync("cashier_server_time", "{}").ConfigureAwait(false);
            DateTimeOffset dto;
            if (!DateTimeOffset.TryParse(json.Trim().Trim('"'), out dto))
                throw new InvalidOperationException("cashier_server_time: unreadable response");
            return dto;
        }

        /// <summary>Sync the local trusted clock with the server (owner rule: every 3 days, hard stop at 5).</summary>
        public async Task<ClockDecision> SyncClockAsync(ServerClockGuard guard)
        {
            if (guard == null) throw new ArgumentNullException("guard");
            var serverNow = await FetchServerTimeAsync().ConfigureAwait(false);
            guard.OnSyncSucceeded(serverNow);
            return guard.Evaluate();
        }

        /// <summary>Label the signed-in account as a cashier account (idempotent).</summary>
        public Task RegisterAccountAsync()
        {
            return _rpc.RpcAsync("cashier_register_account", "{}");
        }

        public async Task<SubscriptionInfo> MySubscriptionAsync()
        {
            var json = await _rpc.RpcAsync("cashier_my_subscription", "{}").ConfigureAwait(false);
            using (var doc = JsonDocument.Parse(json))
            {
                var root = doc.RootElement;
                return new SubscriptionInfo
                {
                    Status = Str(root, "status"),
                    Plan = Str(root, "plan"),
                    ExpiresAt = Date(root, "expires_at"),
                    Lifetime = Bool(root, "lifetime"),
                    SupportUntil = Date(root, "support_until"),
                    DaysLeft = Int(root, "days_left"),
                    ServerNow = Date(root, "server_now"),
                };
            }
        }

        /// <summary>The buyer's typed code (buy screen).</summary>
        public Task<ActivationResult> RedeemCodeAsync(string code)
        {
            return ParseActivation(_rpc.RpcAsync("cashier_redeem_code",
                "{\"p_code\":" + JsonString(code) + "}"));
        }

        /// <summary>Owner panel: who is this identifier? Read-only, grants nothing (626).</summary>
        public async Task<OwnerAccount> OwnerResolveAsync(string identifier)
        {
            try
            {
                var json = await _rpc.RpcAsync("cashier_owner_resolve",
                    "{\"p_identifier\":" + JsonString(identifier) + "}").ConfigureAwait(false);
                using (var doc = JsonDocument.Parse(json))
                {
                    var root = doc.RootElement;
                    var who = new OwnerAccount
                    {
                        Ok = Bool(root, "ok"),
                        UserId = Str(root, "user_id"),
                        FullName = Str(root, "full_name"),
                        Email = Str(root, "email"),
                        Username = Str(root, "username"),
                        Phone = Str(root, "phone"),
                        Role = Str(root, "role"),
                        AccountStatus = Str(root, "account_status"),
                        OwnerExempt = Bool(root, "owner_exempt"),
                        Lifetime = Bool(root, "lifetime"),
                        Plan = Str(root, "plan"),
                        ExpiresAt = Date(root, "expires_at"),
                    };
                    JsonElement shops;
                    if (root.TryGetProperty("shops", out shops) && shops.ValueKind == JsonValueKind.Array)
                    {
                        foreach (var shop in shops.EnumerateArray())
                        {
                            var name = Str(shop, "name");
                            if (!string.IsNullOrEmpty(name)) who.Shops.Add(name);
                        }
                    }
                    return who;
                }
            }
            catch (RpcException ex)
            {
                return new OwnerAccount { Ok = false, Reason = RefusalReason(ex.Body) ?? "SERVER_" + ex.StatusCode, Error = ex.Message };
            }
            catch (Exception ex)
            {
                return new OwnerAccount { Ok = false, Reason = "NETWORK", Error = ex.Message };
            }
        }

        /// <summary>Owner panel: activate a customer by email, phone or username. months null = lifetime.</summary>
        public Task<ActivationResult> OwnerActivateAsync(string identifier, int? months)
        {
            return ParseActivation(_rpc.RpcAsync("cashier_owner_activate",
                "{\"p_identifier\":" + JsonString(identifier) +
                ",\"p_months\":" + (months.HasValue ? months.Value.ToString() : "null") + "}"));
        }

        /// <summary>Owner panel: make a single-use, 30-day code for a buyer who paid through support.</summary>
        public Task<ActivationResult> OwnerCreateCodeAsync(int? months)
        {
            return ParseActivation(_rpc.RpcAsync("cashier_owner_create_code",
                "{\"p_months\":" + (months.HasValue ? months.Value.ToString() : "null") + "}"));
        }

        private static async Task<ActivationResult> ParseActivation(Task<string> call)
        {
            try
            {
                var json = await call.ConfigureAwait(false);
                using (var doc = JsonDocument.Parse(json))
                {
                    var root = doc.RootElement;
                    return new ActivationResult
                    {
                        Ok = Bool(root, "ok"),
                        Reason = Str(root, "reason"),
                        Plan = Str(root, "plan"),
                        Months = Int(root, "months"),
                        ExpiresAt = Date(root, "expires_at"),
                        SupportUntil = Date(root, "support_until"),
                        AlreadyLifetime = Bool(root, "already_lifetime"),
                        ShopsCovered = Int(root, "shops_covered") ?? 0,
                        Code = Str(root, "code"),
                    };
                }
            }
            catch (RpcException ex)
            {
                // The server refused (owner gate, unknown user, bad months...):
                // that is an answer, not a connection problem.
                return new ActivationResult
                {
                    Ok = false,
                    Reason = RefusalReason(ex.Body) ?? "SERVER_" + ex.StatusCode,
                    Error = ex.Message,
                };
            }
            catch (Exception ex)
            {
                return new ActivationResult { Ok = false, Reason = "NETWORK", Error = ex.Message };
            }
        }

        /// <summary>
        /// Pull the Postgres error code out of a PostgREST error body, e.g.
        /// {"code":"P0001","message":"USER_NOT_FOUND"} -> USER_NOT_FOUND.
        /// Returns null for anything that is not a plain code, so the caller
        /// reports the status instead of showing the owner raw SQL text.
        /// </summary>
        internal static string RefusalReason(string body)
        {
            if (string.IsNullOrEmpty(body)) return null;
            string message = null;
            try
            {
                using (var doc = JsonDocument.Parse(body))
                {
                    var root = doc.RootElement;
                    message = Str(root, "message") ?? Str(root, "error") ?? Str(root, "error_description");
                }
            }
            catch
            {
                message = body;
            }
            if (message == null) return null;
            message = message.Trim();
            if (message.Length == 0 || message.Length > 60) return null;
            foreach (var c in message)
            {
                var ok = (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
                if (!ok) return null;
            }
            return message;
        }

        internal static string JsonString(string s)
        {
            if (s == null) return "null";
            var sb = new System.Text.StringBuilder("\"");
            foreach (var c in s)
            {
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    default:
                        if (c < ' ') sb.Append("\\u").Append(((int)c).ToString("x4"));
                        else sb.Append(c);
                        break;
                }
            }
            return sb.Append('"').ToString();
        }

        private static string Str(JsonElement el, string name)
        {
            JsonElement v;
            return el.TryGetProperty(name, out v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
        }

        private static bool Bool(JsonElement el, string name)
        {
            JsonElement v;
            return el.TryGetProperty(name, out v) && v.ValueKind == JsonValueKind.True;
        }

        private static int? Int(JsonElement el, string name)
        {
            JsonElement v;
            if (!el.TryGetProperty(name, out v) || v.ValueKind != JsonValueKind.Number) return null;
            int n;
            return v.TryGetInt32(out n) ? (int?)n : null;
        }

        private static decimal? Dec(JsonElement el, string name)
        {
            JsonElement v;
            if (!el.TryGetProperty(name, out v) || v.ValueKind != JsonValueKind.Number) return null;
            decimal d;
            return v.TryGetDecimal(out d) ? (decimal?)d : null;
        }

        private static DateTimeOffset? Date(JsonElement el, string name)
        {
            var s = Str(el, name);
            DateTimeOffset dto;
            if (s != null && DateTimeOffset.TryParse(s, out dto)) return dto;
            return null;
        }
    }
}
