using System;
using System.IO;
using System.Net.Http;
using System.Text.Json;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Auth;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Protection;
using Sales = Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Staff;
using Delwaqty.Pos.Core.Sync;
using Delwaqty.Pos.Core.Time;

namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Everything the account screens share: the auth client, the RPC client,
    /// the subscription surface and the trusted clock. One instance per app
    /// run, handed to the login, buy, status and owner windows so they never
    /// each build their own HTTP stack or their own clock state.
    ///
    /// The refresh token is sealed with DPAPI (per-install device key), so a
    /// copied data folder cannot sign in on another PC.
    /// </summary>
    public sealed class AccountContext
    {
        public readonly AccountService Accounts;
        public readonly SyncClient Rpc;
        public readonly SubscriptionClient Subscriptions;
        public readonly ServerClockGuard Clock;

        private readonly string _dataDir;
        private readonly string _credPath;
        private readonly ILocalProtector _protector;

        public AuthSession Session { get; private set; }
        public SubscriptionInfo Subscription { get; private set; }
        public ClockDecision ClockDecision { get; private set; }
        public CashierCatalog Catalog { get; private set; }

        public AccountContext(string dataDir)
        {
            var http = new HttpClient { Timeout = TimeSpan.FromSeconds(15) };
            Accounts = new AccountService(PosConfig.SupabaseUrl, PosConfig.SupabaseAnonKey, http);
            Rpc = new SyncClient(PosConfig.SupabaseUrl, PosConfig.SupabaseAnonKey, http);
            Subscriptions = new SubscriptionClient(Rpc);
            Clock = new ServerClockGuard(dataDir, DeviceKeyStore.GetOrCreate(dataDir), DeviceId.GetOrCreate(dataDir));
            _dataDir = dataDir;
            _credPath = Path.Combine(dataDir, "account.cred");
            _protector = LocalProtector.ForPurpose("account-cred");
        }

        public bool SignedIn { get { return Session != null; } }

        /// <summary>
        /// The app's own folder (account and device credentials). Shop data - the receipt
        /// profile, the shop's pictures, the roster - never goes here: it goes to that
        /// shop's scope folder, so two accounts on one PC cannot read each other's.
        /// </summary>
        public string DataDir { get { return _dataDir; } }

        /// <summary>Take a fresh session and persist its refresh token.</summary>
        public void Adopt(AuthSession session)
        {
            Session = session;
            Rpc.AccessToken = session == null ? null : session.AccessToken;
            if (session != null && !string.IsNullOrEmpty(session.RefreshToken))
                SealedCredentialStore.Save(_credPath, session.RefreshToken, session.Email, _protector);
        }

        public async Task<LoginResult> SignInAsync(string identifier, string password)
        {
            var res = await Accounts.SignInAsync(identifier, password).ConfigureAwait(true);
            if (res.Ok)
            {
                Adopt(res.Session);
                await AfterSignInAsync().ConfigureAwait(true);
            }
            return res;
        }

        public async Task<SignUpResult> SignUpAsync(string email, string password, string fullName,
            string phone, string username)
        {
            var res = await Accounts.SignUpAsync(email, password, fullName, phone, username).ConfigureAwait(true);
            if (res.Ok && res.Session != null)
            {
                Adopt(res.Session);
                await AfterSignInAsync().ConfigureAwait(true);
            }
            return res;
        }

        /// <summary>
        /// Claim the username on an account that already exists: the retry the
        /// create-account screen offers when the first choice was taken.
        /// </summary>
        public Task<UsernameResult> ClaimUsernameAsync(string username)
        {
            if (!SignedIn) return Task.FromResult(new UsernameResult { Ok = false, Reason = "NOT_SIGNED_IN" });
            return Accounts.SetUsernameAsync(Session, username);
        }

        private async Task AfterSignInAsync()
        {
            try { await Subscriptions.RegisterAccountAsync().ConfigureAwait(true); }
            catch { /* the label is cosmetic; never block sign-in on it */ }
            await RefreshAsync().ConfigureAwait(true);
        }

        /// <summary>
        /// Re-read the subscription and re-anchor the clock. Never throws. A
        /// failed read keeps the last good answer instead of forgetting it: a
        /// dropped connection is not evidence that a paying customer's
        /// subscription disappeared.
        /// </summary>
        public async Task RefreshAsync()
        {
            try { Subscription = await Subscriptions.MySubscriptionAsync().ConfigureAwait(true); }
            catch { /* keep the previous Subscription */ }
            await SyncNowAsync().ConfigureAwait(true);
        }

        /// <summary>
        /// Refresh the signed-in session's tokens (the account is the one token
        /// source for the till). Persists the new refresh token like Adopt does.
        /// </summary>
        public async Task<bool> RefreshSessionAsync()
        {
            if (Session == null || string.IsNullOrEmpty(Session.RefreshToken)) return false;
            try
            {
                var res = await Accounts.RefreshAsync(Session.RefreshToken).ConfigureAwait(true);
                if (!res.Ok || res.Session == null) return false;
                Adopt(res.Session);
                return true;
            }
            catch
            {
                return false;
            }
        }

        /// <summary>
        /// Apply a successful redemption or activation to the in-memory
        /// subscription before anything re-decides. The grant RPC is
        /// authoritative for what was just bought, and waiting for a second
        /// read to say the same thing is what let a redeemed shop land on a
        /// locked till (#1359). The refresh that follows confirms it with the
        /// server and overwrites this with the canonical answer.
        /// </summary>
        public void ApplyActivation(ActivationResult res)
        {
            Subscription = AccountStatusMap.ApplyActivation(Subscription, res);
        }

        public async Task<ClockDecision> SyncNowAsync()
        {
            try { ClockDecision = await Subscriptions.SyncClockAsync(Clock).ConfigureAwait(true); }
            catch { ClockDecision = Clock.Evaluate(); }
            return ClockDecision;
        }

        public async Task<CashierCatalog> LoadCatalogAsync()
        {
            try { Catalog = await Subscriptions.FetchCatalogAsync().ConfigureAwait(true); }
            catch { Catalog = null; }
            // The sync window and the hard stop are the server's numbers, not ours.
            if (Catalog != null) Clock.Policy.ApplyCatalog(Catalog);
            return Catalog;
        }

        public async Task<ActivationResult> RedeemCodeAsync(string code)
        {
            var res = await Subscriptions.RedeemCodeAsync(code).ConfigureAwait(true);
            if (res.Ok) await RefreshAsync().ConfigureAwait(true);
            return res;
        }

        /// <summary>Who the identifier resolves to, before anything is granted (626).</summary>
        public Task<OwnerAccount> OwnerResolveAsync(string identifier)
        {
            return Subscriptions.OwnerResolveAsync(identifier);
        }

        public Task<ActivationResult> OwnerActivateAsync(string identifier, int? months)
        {
            return Subscriptions.OwnerActivateAsync(identifier, months);
        }

        public Task<ActivationResult> OwnerCreateCodeAsync(int? months)
        {
            return Subscriptions.OwnerCreateCodeAsync(months);
        }

        /// <summary>
        /// Fetch the receipt profile (669), then the shop's two pictures, and cache all of
        /// it in the data root so the paper prints offline. Never throws: a failure leaves
        /// the last cached copy alone.
        /// </summary>
        public async System.Threading.Tasks.Task<Sales.ReceiptProfile> RefreshReceiptProfileAsync(
            string merchantId, string scopeDir)
        {
            try
            {
                var dir = string.IsNullOrEmpty(scopeDir) ? _dataDir : scopeDir;
                var body = await Rpc.ReceiptProfile(merchantId).ConfigureAwait(false);
                var profile = Sales.ReceiptProfile.Parse(body);
                if (profile == null) return null;
                profile.Save(dir);
                await Sales.ReceiptAssets.RefreshAsync(Rpc, dir, profile).ConfigureAwait(false);
                return profile;
            }
            catch { return null; }
        }

        /// <summary>
        /// Load this till's device credential onto the RPC client, registering the PC first
        /// when none is stored (owner session only; the server shows the secret once). Staff
        /// sessions can push and close only after this has returned Ready.
        /// </summary>
        public Task<DeviceRegistrationOutcome> EnsureDeviceAsync(string merchantId, string deviceName, string branchId)
        {
            return DeviceRegistrar.EnsureAsync(Rpc, Path.Combine(_dataDir, "device.cred"),
                () => LocalProtector.ForPurpose("device-cred"), merchantId, deviceName, branchId);
        }

        /// <summary>
        /// The shop's staff roster (cashier_staff_pull), cached so "switch staff" works
        /// offline. Needs a Ready device: the server refuses a roster pull without one.
        /// Never throws; null means the caller keeps whatever it had cached.
        /// </summary>
        public async System.Threading.Tasks.Task<StaffRoster> RefreshStaffRosterAsync(
            string merchantId, string deviceName, string branchId, string scopeDir)
        {
            var outcome = await EnsureDeviceAsync(merchantId, deviceName, branchId).ConfigureAwait(false);
            if (outcome != DeviceRegistrationOutcome.Ready) return null;
            try
            {
                var json = await Rpc.StaffPull(merchantId, Rpc.DeviceId, Rpc.DeviceSecret).ConfigureAwait(false);
                var roster = StaffRoster.Parse(json, DateTimeOffset.UtcNow);
                if (roster != null) new StaffRosterCache(string.IsNullOrEmpty(scopeDir) ? _dataDir : scopeDir).Save(json);
                return roster;
            }
            catch { return null; }
        }

        /// <summary>Restore a sealed session at startup. Never throws.</summary>
        public bool TryRestoreSession()
        {
            try
            {
                string refresh, email;
                if (!SealedCredentialStore.TryLoad(_credPath, _protector, out refresh, out email)) return false;
                var res = Accounts.RefreshAsync(refresh).GetAwaiter().GetResult();
                if (!res.Ok) return false;
                Adopt(res.Session);
                return true;
            }
            catch
            {
                return false;
            }
        }

        public void SignOut()
        {
            Session = null;
            Subscription = null;
            Rpc.AccessToken = null;
            SealedCredentialStore.Clear(_credPath);
        }

        /// <summary>The shop this account owns, or null for a standalone buyer.</summary>
        public sealed class ShopProfile
        {
            public string Id;
            public string Name;
            public string Type;
            public string Phone;
            public string Address;
        }

        /// <summary>
        /// Resolve the account's shop (resolve_my_merchant) and read its public
        /// profile. Null means the account has no merchant yet: the cashier then
        /// runs local-only until the account becomes a merchant.
        /// </summary>
        public async Task<ShopProfile> LoadShopAsync()
        {
            if (!SignedIn) return null;
            try
            {
                var idJson = await Rpc.RpcAsync("resolve_my_merchant", "{}").ConfigureAwait(true);
                var raw = (idJson ?? "").Trim().Trim(QuoteChar);
                Guid id;
                if (!Guid.TryParse(raw, out id)) return null;
                var shopId = id.ToString("D");
                var json = await Rpc.RestGetAsync("merchants?select=id,name,type,phone,address&id=eq." + shopId)
                    .ConfigureAwait(true);
                using (var doc = JsonDocument.Parse(json))
                {
                    if (doc.RootElement.ValueKind != JsonValueKind.Array || doc.RootElement.GetArrayLength() == 0)
                        return null;
                    var el = doc.RootElement[0];
                    return new ShopProfile
                    {
                        Id = shopId,
                        Name = Str(el, "name"),
                        Type = Str(el, "type"),
                        Phone = Str(el, "phone"),
                        Address = Str(el, "address"),
                    };
                }
            }
            catch
            {
                return null;
            }
        }

        private const char QuoteChar = (char)34;

        private static string Str(JsonElement el, string name)
        {
            JsonElement v;
            return el.TryGetProperty(name, out v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
        }

        /// <summary>What the app should show right now.</summary>
        public StartupDecision Decide()
        {
            // Evaluate fresh: the catalog may have just replaced the policy
            // numbers, and the decision must use the server's, not a cached one.
            return StartupGate.Decide(SignedIn, Clock.Evaluate(), Subscription,
                Catalog != null ? Catalog.RenewBannerDays : 7);
        }
    }
}
