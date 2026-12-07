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

        /// <summary>
        /// The shop this PC registered with no network, or null when there is none for
        /// this account. <paramref name="unreadable"/> separates "there is none" from
        /// "there is one and it will not parse": the second must stop the caller, because
        /// registering a second shop over the first one's sales is the failure to avoid.
        /// </summary>
        public LocalShop RegisteredLocalShop(out bool unreadable)
        {
            unreadable = false;
            return SignedIn ? LocalShopStore.Load(_dataDir, Session.UserId, out unreadable) : null;
        }

        /// <summary>
        /// The server named a real shop for this account, so a local record left over from
        /// offline registration is claimed as of now. Without this, a later launch that
        /// cannot reach the server would resurrect the unclaimed shop over the claimed one.
        /// Harmless when there is no local record, or when it already names this shop.
        /// </summary>
        public void MarkLocalShopClaimed(string merchantId)
        {
            if (!SignedIn || string.IsNullOrWhiteSpace(merchantId)) return;
            string ignored;
            LocalShopStore.TryClaim(_dataDir, Session.UserId, merchantId, out ignored);
        }

        /// <summary>
        /// Register the shop on this PC because the server could not be reached. Nothing
        /// is bound by it: the platform learns about this shop only through the claim,
        /// which carries the device credential and is decided by the server.
        /// </summary>
        public LocalShop RegisterShopLocally(string name, string type)
        {
            if (!SignedIn) throw new InvalidOperationException("NOT_SIGNED_IN");
            return LocalShopStore.Create(_dataDir, Session.UserId, name, type, DateTimeOffset.UtcNow);
        }

        /// <summary>The pending device credential for this account, sealed on this PC.</summary>
        public PendingDevice PendingDeviceOrNull(out bool unreadable)
        {
            unreadable = false;
            if (!SignedIn) return null;
            return PendingDeviceStore.TryLoad(PendingDeviceStore.PathFor(_dataDir), Session.UserId,
                LocalProtector.ForPurpose("pending-device"), out unreadable);
        }

        /// <summary>
        /// Ask the server for a pending device credential for a shop that exists only on this
        /// PC (cashier_enrol_pending_device, 1083). Null when the server refused or nothing
        /// answered: this path can do nothing different about either, and the shop keeps
        /// selling on the device without one.
        /// </summary>
        public async Task<PendingDevice> EnrolPendingDeviceAsync(string localShopId, string deviceName)
        {
            if (!SignedIn || string.IsNullOrEmpty(localShopId)) return null;
            var body = "{\"p_local_shop_id\":" + JsonSerializer.Serialize(localShopId ?? "") +
                       ",\"p_name\":" + JsonSerializer.Serialize(deviceName ?? "") + "}";
            string json;
            try
            {
                json = await Rpc.RpcAsync("cashier_enrol_pending_device", body).ConfigureAwait(false);
            }
            catch (Exception)
            {
                return null;
            }
            try
            {
                using (var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(json) ? "null" : json))
                {
                    if (doc.RootElement.ValueKind != JsonValueKind.Object) return null;
                    JsonElement okEl, idEl, secretEl, expEl;
                    if (!doc.RootElement.TryGetProperty("ok", out okEl) || okEl.ValueKind != JsonValueKind.True) return null;
                    if (!doc.RootElement.TryGetProperty("pending_device_id", out idEl) || idEl.ValueKind != JsonValueKind.String) return null;
                    if (!doc.RootElement.TryGetProperty("device_secret", out secretEl) || secretEl.ValueKind != JsonValueKind.String) return null;
                    var expires = DateTimeOffset.UtcNow.AddDays(7);
                    if (doc.RootElement.TryGetProperty("expires_at", out expEl) && expEl.ValueKind == JsonValueKind.String)
                    {
                        DateTimeOffset parsed;
                        if (DateTimeOffset.TryParse(expEl.GetString(), out parsed)) expires = parsed;
                    }
                    var device = new PendingDevice
                    {
                        PendingId = idEl.GetString(),
                        Secret = secretEl.GetString(),
                        LocalShopId = localShopId,
                        UserId = Session.UserId,
                        ExpiresAtUtc = expires,
                    };
                    PendingDeviceStore.Save(PendingDeviceStore.PathFor(_dataDir), device,
                        LocalProtector.ForPurpose("pending-device"));
                    return device;
                }
            }
            catch (Exception)
            {
                return null;
            }
        }

        /// <summary>
        /// Claim a shop registered on this PC (cashier_claim_local_shop, 1084): enrol a
        /// credential first when there is none, then bind the shop to a merchant. Returns the
        /// shop to run as, or null when nothing answered or the claim was refused - and on null
        /// the local shop is left exactly as it was, because the till keeps selling on it.
        ///
        /// A credential that exists and will not open is NOT a reason to enrol a second one:
        /// that credential is the proof the claim asks for, and replacing it would leave the
        /// server holding a row this PC cannot prove.
        /// </summary>
        public async Task<ShopProfile> ClaimLocalShopAsync(ShopProfile localShop, string deviceName)
        {
            if (!SignedIn || localShop == null || !LocalShopStore.IsLocalId(localShop.Id)) return null;
            bool unreadable;
            var device = PendingDeviceOrNull(out unreadable);
            if (device == null)
            {
                if (unreadable) return null;
                device = await EnrolPendingDeviceAsync(localShop.Id, deviceName).ConfigureAwait(false);
                if (device == null) return null;
            }
            var body = "{\"p_local_shop_id\":" + JsonSerializer.Serialize(localShop.Id) +
                       ",\"p_pending_device_id\":" + JsonSerializer.Serialize(device.PendingId) +
                       ",\"p_device_secret\":" + JsonSerializer.Serialize(device.Secret) +
                       ",\"p_name\":" + JsonSerializer.Serialize(localShop.Name ?? "") +
                       ",\"p_type\":" + JsonSerializer.Serialize(localShop.Type ?? "") + "}";
            string json;
            try
            {
                json = await Rpc.RpcAsync("cashier_claim_local_shop", body).ConfigureAwait(false);
            }
            catch (Exception)
            {
                return null;
            }
            try
            {
                using (var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(json) ? "null" : json))
                {
                    if (doc.RootElement.ValueKind != JsonValueKind.Object) return null;
                    JsonElement okEl, merchantEl;
                    if (!doc.RootElement.TryGetProperty("ok", out okEl) || okEl.ValueKind != JsonValueKind.True) return null;
                    if (!doc.RootElement.TryGetProperty("merchant_id", out merchantEl) || merchantEl.ValueKind != JsonValueKind.String) return null;
                    var merchant = merchantEl.GetString();
                    if (string.IsNullOrEmpty(merchant)) return null;
                    string reason;
                    if (!LocalShopStore.TryClaim(_dataDir, Session.UserId, merchant, out reason)) return null;
                    // The credential is a real device row on the server now; the pending record
                    // has done its job and must not be replayed at the next launch.
                    PendingDeviceStore.Clear(PendingDeviceStore.PathFor(_dataDir));
                    return new ShopProfile { Id = merchant, Name = localShop.Name, Type = localShop.Type };
                }
            }
            catch (Exception)
            {
                return null;
            }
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

        /// <summary>What cashier_create_shop answered: the shop id, or why not.</summary>
        public sealed class CreateShopResult
        {
            /// <summary>The shop the server named, or null when the call did not create one.</summary>
            public string ShopId;
            /// <summary>Null on success, else the server's reason or the transport error.</summary>
            public string Error;
            /// <summary>
            /// True when nothing answered (no route, a timeout, a refused socket) rather
            /// than the server answering and saying no. Only this case may register the
            /// shop on this PC: a refusal is final, and a shop registered against one would
            /// queue its sales for a claim that can never succeed.
            /// </summary>
            public bool Unreachable;
        }

        /// <summary>
        /// Name the account's shop (cashier_create_shop, migration 796). Hands back the
        /// shop id the server created, or the server's reason / the transport error. The
        /// shop is 'pending' and invisible to customers; the server mirrors the owner's
        /// active cashier license onto it, so a buyer who paid first can sell straight away.
        /// </summary>
        public async Task<CreateShopResult> CreateShopAsync(string name, string type)
        {
            if (!SignedIn) return new CreateShopResult { Error = "NOT_SIGNED_IN" };
            var body = "{\"p_name\":" + JsonSerializer.Serialize(name ?? "") +
                       ",\"p_type\":" + JsonSerializer.Serialize(type ?? "") + "}";
            string json;
            try
            {
                json = await Rpc.RpcAsync("cashier_create_shop", body).ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                // No answer is not a refusal, and the caller has to be able to tell:
                // only "nothing came back" may fall back to registering the shop here.
                return new CreateShopResult
                {
                    Error = ex.Message,
                    Unreachable = TransportFailure.IsNoAnswer(ex),
                };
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
                            return new CreateShopResult { Error = reasonEl.GetString() };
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
