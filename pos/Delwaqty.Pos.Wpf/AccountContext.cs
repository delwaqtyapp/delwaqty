using System;
using System.IO;
using System.Net.Http;
using System.Text.Json;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Accounts;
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

        /// <summary>
        /// The shop this PC created for the signed-in account, remembered across
        /// launches. resolve_my_merchant answers nothing for a provider-role account
        /// whose shop has no approved provider_business_profiles link, and a cashier
        /// shop is created without one, so the resolver alone loses the shop on
        /// every restart: the till asks for its name again and "بعدين" leaves it
        /// unlinked. The stored id is a hint, never an authorization: it is read
        /// back through get_my_merchant_profile, which decides for itself whether
        /// this account may see that shop, so a stale or foreign id resolves to
        /// nothing and is dropped. It is stored against the account id, so a second
        /// account on the same PC never inherits it.
        /// </summary>
        public void RememberCreatedShop(string shopId)
        {
            if (!SignedIn) return;
            CreatedShopStore.Save(_dataDir, Session.UserId, shopId);
        }

        /// <summary>The remembered shop id for this account, or null.</summary>
        public string RememberedCreatedShop()
        {
            return SignedIn ? CreatedShopStore.Load(_dataDir, Session.UserId) : null;
        }

        /// <summary>Drop the hint: the server answered and would not give this account the shop.</summary>
        public void ForgetCreatedShop()
        {
            CreatedShopStore.Forget(_dataDir);
        }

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
        /// The shop lookup, with its two different failures kept apart: an account
        /// with no merchant at all (NoShop, the standalone buyer) and a lookup that
        /// could not answer (Error: refused, unreachable, timed out or unreadable).
        /// They used to collapse into one null, which is how a till whose profile
        /// read was refused ran a whole day believing it was a standalone buyer.
        /// </summary>
        public sealed class ShopResolution
        {
            public ShopProfile Shop;
            public bool NoShop;
            public string Error;
            public bool Resolved { get { return Shop != null; } }
        }

        /// <summary>
        /// Resolve the account's shop and read its profile. The id still comes from
        /// resolve_my_merchant (it owns the multi-shop selection); the profile comes
        /// from get_my_merchant_profile(p_merchant_id), a definer RPC. It cannot be a
        /// PostgREST read any more: migration 556 revoked SELECT on merchants from
        /// authenticated (only id is left), so the old read was refused with 42501
        /// for every account.
        /// </summary>
        public async Task<ShopResolution> ResolveShopAsync()
        {
            if (!SignedIn) return new ShopResolution { NoShop = true };
            string idJson;
            try
            {
                idJson = await Rpc.RpcAsync("resolve_my_merchant", "{}").ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                return new ShopResolution { Error = "resolve_my_merchant: " + ex.Message };
            }
            // The classification lives in Core so it can be tested: "no shop" opens
            // the create-my-shop screen, an unreadable answer must not.
            var answer = ShopAnswer.Parse(idJson);
            if (answer.Kind == ShopAnswerKind.Unreadable)
                return new ShopResolution { Error = "resolve_my_merchant: unreadable answer: " + answer.Raw };
            if (answer.Kind == ShopAnswerKind.NoShop)
                return new ShopResolution { NoShop = true };
            return await ReadProfileAsync(answer.ShopId).ConfigureAwait(false);
        }

        /// <summary>
        /// The profile of a shop id the caller already has. The create-my-shop screen
        /// uses this with the id cashier_create_shop answered, because resolving again
        /// answers nothing for a provider-role account and would leave the till
        /// local-only with no message.
        /// </summary>
        public async Task<ShopResolution> LoadShopProfileAsync(string shopId)
        {
            if (!SignedIn || string.IsNullOrWhiteSpace(shopId)) return new ShopResolution { NoShop = true };
            return await ReadProfileAsync(shopId).ConfigureAwait(false);
        }

        /// <summary>get_my_merchant_profile, parsed. No UI state is touched here.</summary>
        private async Task<ShopResolution> ReadProfileAsync(string shopId)
        {
            string profileJson;
            try
            {
                profileJson = await Rpc.RpcAsync("get_my_merchant_profile",
                    "{\"p_merchant_id\":\"" + shopId + "\"}").ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                return new ShopResolution { Error = "get_my_merchant_profile: " + ex.Message };
            }
            try
            {
                var body = string.IsNullOrWhiteSpace(profileJson) ? "null" : profileJson;
                using (var doc = JsonDocument.Parse(body))
                {
                    if (doc.RootElement.ValueKind != JsonValueKind.Object)
                        // resolve_my_merchant named a shop this account cannot read back.
                        return new ShopResolution { Error = "PROFILE_NOT_READABLE" };
                    var el = doc.RootElement;
                    return new ShopResolution
                    {
                        Shop = new ShopProfile
                        {
                            Id = shopId,
                            Name = Str(el, "name"),
                            Type = Str(el, "type"),
                            Phone = Str(el, "phone"),
                            Address = Str(el, "address"),
                        },
                    };
                }
            }
            catch (JsonException ex)
            {
                return new ShopResolution { Error = "profile parse: " + ex.Message };
            }
        }

        /// <summary>What cashier_lookup_merchant_by_phone answered: the account the shop will belong
        /// to, or why the number did not resolve (migration 1448).</summary>
        public sealed class OwnerLookupResult
        {
            /// <summary>The merchant's users.id, or null when the number resolved to nobody.</summary>
            public string OwnerUserId;
            /// <summary>Null on success, else the server's reason or the transport error.</summary>
            public string Error;
            /// <summary>True only when there is an owner to name. OWNER_NOT_PERMITTED is a refusal, and
            /// the window reads it as "you are creating your own shop" rather than as a failure.</summary>
            public bool Ok { get { return !string.IsNullOrEmpty(OwnerUserId); } }
        }

        /// <summary>What cashier_create_shop answered: the shop id, or why not.</summary>
        public sealed class CreateShopResult
        {
            /// <summary>The shop the server named, or null when the call did not create one.</summary>
            public string ShopId;
            /// <summary>Null on success, else the server's reason or the transport error.</summary>
            public string Error;
            /// <summary>The server's did_you_mean type key on UNKNOWN_SHOP_TYPE
            /// (1387), or null when it suggested nothing. Carried through so
            /// the screen can name the suggested type instead of dropping it.</summary>
            public string DidYouMean;
        }

        /// <summary>
        /// Name the account's shop (cashier_create_shop, migration 796). Hands back the
        /// shop id the server created, or the server's reason / the transport error. The
        /// shop is 'pending' and invisible to customers; the server mirrors the owner's
        /// active cashier license onto it, so a buyer who paid first can sell straight away.
        /// The type must be one of ShopTypes.CashierTypes: the server refuses anything
        /// else with TYPE_NOT_CASHIER instead of storing it as 'general'.
        /// </summary>
        public async Task<CreateShopResult> CreateShopAsync(string name, string type)
        {
            return await CreateShopAsync(name, type, null).ConfigureAwait(false);
        }

        /// <summary>
        /// The same door with the merchant it is being created for (migration 1444's p_owner_user_id).
        /// A null owner is what a merchant's own signup sends and keeps the shipped behaviour; the
        /// platform owner must name one, and 1444 refuses him with OWNER_REQUIRED otherwise. The id comes
        /// from <see cref="LookupMerchantByPhoneAsync"/> - the client never invents an owner.
        /// </summary>
        public async Task<CreateShopResult> CreateShopAsync(string name, string type, string ownerUserId)
        {
            var body = "{\"p_name\":" + JsonSerializer.Serialize(name ?? "") +
                       ",\"p_type\":" + JsonSerializer.Serialize(type ?? "") +
                       ",\"p_owner_user_id\":" + JsonUuidOrNull(ownerUserId) + "}";
            return await CreateShopCallAsync("cashier_create_shop", body).ConfigureAwait(false);
        }

        /// <summary>
        /// Name the account's shop when its activity is not in the type list
        /// (cashier_create_shop_with_type_request). The server creates the shop as
        /// 'general' so it can sell at once, and records the written activity as a
        /// type request for the admin to approve; approval flips the shop to the
        /// approved type. Same answer shape as CreateShopAsync.
        /// </summary>
        public async Task<CreateShopResult> CreateShopWithTypeRequestAsync(string name, string requestedType)
        {
            return await CreateShopWithTypeRequestAsync(name, requestedType, null).ConfigureAwait(false);
        }

        /// <summary>Same owner rule on the type-request door: the shop is the merchant's, and the
        /// activity request is recorded against it.</summary>
        public async Task<CreateShopResult> CreateShopWithTypeRequestAsync(
            string name, string requestedType, string ownerUserId)
        {
            var body = "{\"p_name\":" + JsonSerializer.Serialize(name ?? "") +
                       ",\"p_requested_type\":" + JsonSerializer.Serialize(requestedType ?? "") +
                       ",\"p_owner_user_id\":" + JsonUuidOrNull(ownerUserId) + "}";
            return await CreateShopCallAsync("cashier_create_shop_with_type_request", body).ConfigureAwait(false);
        }

        /// <summary>
        /// A merchant's phone to the account a shop created for him belongs to (migration 1448). The
        /// server normalizes the number and matches only verified ones, so the client sends what the
        /// operator typed: a second normalizer here would be a second rule, and the day the two disagree
        /// is the day a merchant's shop is created for somebody else.
        /// </summary>
        public async Task<OwnerLookupResult> LookupMerchantByPhoneAsync(string phone)
        {
            if (!SignedIn) return new OwnerLookupResult { Error = "NOT_SIGNED_IN" };
            var body = "{\"p_phone\":" + JsonSerializer.Serialize(phone ?? "") + "}";
            string json;
            try
            {
                json = await Rpc.RpcAsync("cashier_lookup_merchant_by_phone", body).ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                return new OwnerLookupResult { Error = ex.Message };
            }
            try
            {
                using (var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(json) ? "null" : json))
                {
                    if (doc.RootElement.ValueKind == JsonValueKind.Object)
                    {
                        JsonElement okEl, idEl, reasonEl;
                        if (doc.RootElement.TryGetProperty("ok", out okEl) && okEl.ValueKind == JsonValueKind.True)
                        {
                            var id = doc.RootElement.TryGetProperty("owner_user_id", out idEl)
                                     && idEl.ValueKind == JsonValueKind.String
                                ? idEl.GetString()
                                : null;
                            return new OwnerLookupResult { OwnerUserId = id };
                        }
                        if (doc.RootElement.TryGetProperty("reason", out reasonEl)
                            && reasonEl.ValueKind == JsonValueKind.String)
                        {
                            return new OwnerLookupResult { Error = reasonEl.GetString() };
                        }
                    }
                    return new OwnerLookupResult { Error = "UNEXPECTED_ANSWER" };
                }
            }
            catch (JsonException ex)
            {
                return new OwnerLookupResult { Error = "parse: " + ex.Message };
            }
        }

        /// <summary>
        /// The owner as JSON. The door takes a uuid, and an empty string is not one: PostgREST would
        /// refuse the whole call as a malformed argument. "Nobody named" is JSON null, which is the
        /// value 1444 reads as "this is the caller's own shop".
        /// </summary>
        private static string JsonUuidOrNull(string id)
        {
            return string.IsNullOrWhiteSpace(id) ? "null" : JsonSerializer.Serialize(id);
        }

        private async Task<CreateShopResult> CreateShopCallAsync(string rpc, string body)
        {
            if (!SignedIn) return new CreateShopResult { Error = "NOT_SIGNED_IN" };
            string json;
            try
            {
                json = await Rpc.RpcAsync(rpc, body).ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                return new CreateShopResult { Error = ex.Message };
            }
            try
            {
                using (var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(json) ? "null" : json))
                {
                    if (doc.RootElement.ValueKind == JsonValueKind.Object)
                    {
                        JsonElement okEl, reasonEl, shopEl;
                        if (doc.RootElement.TryGetProperty("ok", out okEl) && okEl.ValueKind == JsonValueKind.True)
                        {
                            var created = doc.RootElement.TryGetProperty("shop_id", out shopEl)
                                          && shopEl.ValueKind == JsonValueKind.String
                                ? shopEl.GetString()
                                : null;
                            return new CreateShopResult { ShopId = created };
                        }
                        if (doc.RootElement.TryGetProperty("reason", out reasonEl) && reasonEl.ValueKind == JsonValueKind.String)
                        {
                            JsonElement hintEl;
                            var hint = doc.RootElement.TryGetProperty("did_you_mean", out hintEl)
                                       && hintEl.ValueKind == JsonValueKind.String
                                ? hintEl.GetString()
                                : null;
                            return new CreateShopResult { Error = reasonEl.GetString(), DidYouMean = hint };
                        }
                    }
                    return new CreateShopResult { Error = "UNEXPECTED_ANSWER" };
                }
            }
            catch (JsonException ex)
            {
                return new CreateShopResult { Error = "parse: " + ex.Message };
            }
        }

        /// <summary>
        /// Profile only, for callers that only need the shop. Null means either
        /// "no shop" or "could not read it"; a caller that must tell them apart
        /// uses ResolveShopAsync.
        /// </summary>
        public async Task<ShopProfile> LoadShopAsync()
        {
            var res = await ResolveShopAsync().ConfigureAwait(true);
            return res == null ? null : res.Shop;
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
