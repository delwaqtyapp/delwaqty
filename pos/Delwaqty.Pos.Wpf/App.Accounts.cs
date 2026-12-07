using System;
using System.IO;
using System.Windows;
using Delwaqty.Pos.Core.Accounts;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Delwaqty.Pos.Core.Time;

namespace Delwaqty.Pos.Wpf
{
    public partial class App
    {
        /// <summary>
        /// Account-first startup (migration 624). The signed-in account decides
        /// what the app shows, through StartupGate:
        ///   login -> buy (no subscription) -> till,
        ///   owner exempt straight to the till,
        ///   clock hard stop / tampered clock -> must reach the server first.
        ///
        /// A standalone buyer (account with a subscription and no shop) runs
        /// LOCAL-ONLY: selling, printing and the local journal work on this
        /// device, the subscription and the clock still sync online, and no
        /// order or catalog sync happens until the account becomes a merchant.
        /// </summary>
        private void StartAccountFlow(string rootDir)
        {
            var accounts = new AccountContext(rootDir);
            accounts.TryRestoreSession();
            if (accounts.SignedIn) RunBlocking(accounts.RefreshAsync(), 8);
            // The catalog is public, so it loads signed out too: it carries the
            // sync window, the hard stop and the renew-banner days.
            RunBlocking(accounts.LoadCatalogAsync(), 8);

            var decision = accounts.Decide();
            if (decision.Screen == StartupScreen.Login)
            {
                var auth = new AuthWindow(accounts);
                if (auth.ShowDialog() != true)
                {
                    Shutdown();
                    return;
                }
                decision = accounts.Decide();
            }

            if (decision.Screen == StartupScreen.BlockedOffline)
            {
                // One bounded attempt first: most shops just need the retry
                // they would have made themselves, and nobody should have to
                // press a button for it. The lock screen is for when that
                // fails, and it carries the reason and the support number.
                RunBlocking(accounts.SyncNowAsync(), 12);
                decision = accounts.Decide();
                if (decision.Screen == StartupScreen.BlockedOffline)
                {
                    var locked = new LockWindow(
                        decision.Reason,
                        accounts.Catalog != null ? accounts.Catalog.SupportWhatsApp : null,
                        accounts.ClockDecision != null ? accounts.ClockDecision.SinceSync : (System.TimeSpan?)null,
                        accounts.Catalog != null ? accounts.Catalog.OfflineHardStopDays : 0);
                    locked.SyncAsync = async () =>
                    {
                        await accounts.SyncNowAsync();
                        return accounts.Decide().Screen != StartupScreen.BlockedOffline;
                    };
                    var unlocked = locked.ShowDialog() == true;
                    decision = accounts.Decide();
                    if (!unlocked || decision.Screen == StartupScreen.BlockedOffline)
                    {
                        Shutdown();
                        return;
                    }
                }
            }

            if (decision.Screen == StartupScreen.BuyProgram)
            {
                var buy = new BuyWindow(accounts, accounts.Catalog, accounts.Subscription, decision.OwnerExempt);
                if (buy.ShowDialog() != true)
                {
                    Shutdown();
                    return;
                }
                decision = accounts.Decide();
            }

            AccountContext.ShopProfile shop = null;
            string shopError = null;
            if (accounts.SignedIn)
            {
                // Two outcomes are NOT the same thing: "this account has no shop"
                // (the standalone buyer, handled by the create-my-shop screen) and
                // "the lookup did not answer". The second one used to look exactly
                // like the first, so a till whose profile read was refused ran the
                // whole day local-only with nobody the wiser.
                var resolution = RunBlocking(accounts.ResolveShopAsync(), 10);
                if (resolution == null)
                    shopError = "انتهت مهلة قراءة بيانات المتجر";
                else
                {
                    shop = resolution.Shop;
                    shopError = resolution.Error;
                }
                // No shop yet: name it here, once (migration 796). Without this a
                // new buyer stays a standalone account forever, which is the second
                // road into silent local-only mode. "بعدين" is a real choice: the
                // till opens, the badge says it is not linked, and this returns at
                // the next launch.
                if (shop == null && shopError == null && resolution != null && resolution.NoShop)
                {
                    // A shop this PC already created for this account is only being
                    // asked for again because resolve_my_merchant cannot see it (it
                    // answers nothing for a provider-role account with no approved
                    // provider_business_profiles link). Read it back instead of
                    // prompting: the profile RPC authorizes the caller, so a stale id
                    // resolves to nothing and the prompt still happens.
                    var remembered = accounts.RememberedCreatedShop();
                    if (remembered != null)
                    {
                        var back = RunBlocking(accounts.LoadShopProfileAsync(remembered), 10);
                        if (back != null && back.Resolved)
                        {
                            shop = back.Shop;
                        }
                        else if (back != null && (back.Error == null || back.Error == "PROFILE_NOT_READABLE"))
                        {
                            // The server answered and this account cannot have that
                            // shop any more: the hint is dead, stop carrying it.
                            accounts.ForgetCreatedShop();
                        }
                        else
                        {
                            // No answer at all (offline, timeout, refusal). The shop may
                            // well exist, so do NOT ask for its name here: naming it
                            // again would create a second one. Open unlinked and say so.
                            shopError = back == null ? "انتهت مهلة قراءة بيانات المتجر" : back.Error;
                        }
                    }
                }
                // The server named a real shop, so a local record for this account is claimed
                // as of now - a later offline launch must not resurrect an unclaimed shop
                // over a claimed one.
                if (shop != null && !LocalShopStore.IsLocalId(shop.Id))
                    accounts.MarkLocalShopClaimed(shop.Id);
                // A shop this PC registered with no network. It IS the shop until it is
                // claimed: the till shows the name and type the owner chose, and its sales
                // keep queueing in the local scope that record owns. Read before the prompt
                // so an unclaimed shop is never asked for its name a second time.
                if (shop == null)
                {
                    bool unreadableLocal;
                    var local = accounts.RegisteredLocalShop(out unreadableLocal);
                    if (local != null)
                    {
                        shop = LocalShopProfile(local);
                        shopError = null;
                    }
                    else if (unreadableLocal)
                    {
                        // Unreadable is not absent. Registering a second shop over the
                        // first one's sales is the one thing this must not do.
                        shopError = "ملف المتجر المحلي غير مقروء";
                    }
                }
                // A shop registered on this PC is claimed on the first launch that can reach the
                // server: the credential is enrolled if there is none, then the claim binds the
                // shop. Nothing is attempted when nothing answered, and a refusal leaves the
                // local shop exactly as it was - the till keeps selling on it either way.
                if (shop != null && LocalShopStore.IsLocalId(shop.Id) && shopError == null
                    && resolution != null && resolution.NoShop)
                {
                    var claimed = RunBlocking(accounts.ClaimLocalShopAsync(shop, DeviceNameForThisPc()), 25);
                    if (claimed != null)
                    {
                        shop = claimed;
                        accounts.RememberCreatedShop(claimed.Id);
                    }
                }
                if (shop == null && shopError == null && resolution != null && resolution.NoShop)
                {
                    var createShop = new CreateShopWindow(accounts);
                    if (createShop.ShowDialog() == true)
                    {
                        if (createShop.CreatedLocalShop != null)
                        {
                            // Registered here because nothing answered. There is nothing to
                            // resolve: the platform has not heard of this shop yet.
                            shop = LocalShopProfile(createShop.CreatedLocalShop);
                            shopError = null;
                        }
                        else
                        {
                            // The id the server answered with, not a second resolve:
                            // resolve_my_merchant returns nothing for a provider-role
                            // account, and a shop that exists but cannot be resolved is
                            // a till that runs local-only with no message.
                            var again = RunBlocking(accounts.LoadShopProfileAsync(createShop.CreatedShopId), 10);
                            if (again == null)
                                shopError = "انتهت مهلة قراءة بيانات المتجر";
                            else
                            {
                                shop = again.Shop;
                                shopError = again.Error;
                                if (shop != null) accounts.RememberCreatedShop(shop.Id);
                            }
                        }
                    }
                }
                if (shopError != null)
                    // One plain line: the shop owner is the reader, not support. The
                    // technical reason stays in the sync line and the badge.
                    MessageBox.Show(
                        "الجهاز مش متوصل بمتجرك دلوقتي، فالمبيعات بتتسجل هنا ومش بتترفع. " +
                        "اقفل البرنامج وافتحه تاني وانت متصل بالإنترنت، ولو المشكلة فضلت كلّم الدعم.",
                        "دلوقتي كاشير", MessageBoxButton.OK, MessageBoxImage.Warning);
            }
            // The till registers itself (or loads its stored credential) before anything
            // else: staff sessions need it, and the paper prints the till's own name. The
            // device and the receipt profile share ONE startup budget, so a slow or dead
            // network costs a few seconds once, not thirty.
            var activation = new ActivationService(rootDir, PosConfig.BuildFlavor);
            var networkDead = false;
            if (shop != null)
            {
                var outcome = RunBlocking(accounts.EnsureDeviceAsync(shop.Id, DeviceNameForThisPc(), null), 6);
                // Only a problem the owner can act on is worth a message at startup.
                // A session or permission refusal is not: the device is re-checked when a
                // staff sale needs it, and the till keeps selling meanwhile.
                if (outcome == Delwaqty.Pos.Core.Staff.DeviceRegistrationOutcome.NameTaken)
                {
                    // Two identical PCs on one shop both send the same machine name: retry
                    // once with a short machine suffix so this till still registers.
                    outcome = RunBlocking(accounts.EnsureDeviceAsync(shop.Id, DeviceNameWithSuffix(), null), 4);
                }
                if (outcome == Delwaqty.Pos.Core.Staff.DeviceRegistrationOutcome.NameTaken ||
                    outcome == Delwaqty.Pos.Core.Staff.DeviceRegistrationOutcome.NoRoom ||
                    outcome == Delwaqty.Pos.Core.Staff.DeviceRegistrationOutcome.StoreFailed)
                    ShowDeviceRegistrationProblem(
                        Delwaqty.Pos.Core.Staff.DeviceRegistrar.MessageFor(outcome));
                // A dead connection will not serve the profile either: skip it and start.
                networkDead = outcome == Delwaqty.Pos.Core.Staff.DeviceRegistrationOutcome.Network;
            }
            // The receipt profile (shop logo, owner name, the shop's own QR picture, the
            // till's name) is cached in the SHOP's own folder, so every receipt prints
            // without a connection and no other account on this PC can read it.
            if (shop != null && !networkDead)
                RunBlocking(accounts.RefreshReceiptProfileAsync(shop.Id, activation.ScopeDirFor(shop.Id)), 4);

            // Upgrade completeness: unverifiable legacy flat-layout data with an
            // unsynced queue sitting at the data root must not be bypassed by a
            // fresh account scope - the old till's queue would vanish silently.
            var repair = activation.LegacyRepairReason(shop != null ? shop.Id : null);
            if (repair != null)
            {
                MessageBox.Show(
                    "توجد بيانات قديمة على هذا الجهاز لم تُرفع، ولا يمكن تحديد المتجر الذي تتبعه (" +
                    repair + ").\nلم يُحذف أي شيء. اتصل بالدعم لنقلها أو أرشفتها قبل بدء البيع.",
                    "دلوقتي كاشير", MessageBoxButton.OK, MessageBoxImage.Error);
                Shutdown();
                return;
            }

            // Before the shop scope is sealed and opened: a buyer who sold as a
            // standalone and has just become a merchant gets their local till
            // data carried over, or it would be stranded outside the shop.
            if (shop != null && accounts.Session != null)
                OfferLocalDataAdoption(rootDir, accounts, shop);

            // Retry path: items that never reached the server (created locally,
            // or adopted from the local scope while offline) still carry a local
            // id and are published here on every merchant launch.
            // Not for a local shop: publishing an item needs a merchant the server knows, and a
            // local id can only be refused. Those items go up on the launch after the claim,
            // which is the same path every other stranded item takes.
            if (shop != null && !LocalShopStore.IsLocalId(shop.Id))
                PublishLocalItems(accounts, shop, activation.ScopeDirFor(shop.Id));

            var state = BuildAccountState(accounts, shop, activation, shopError);
            activation.AdoptAccountState(state);

            var main = new MainWindow(activation, state);
            main.Accounts = accounts;
            // "Switch staff" and the customer QR screen both need the account context and
            // the till's device; the till owns them here, not inside the window.
            // No staff switch for a shop the platform has not heard of: there is no roster to
            // pull and no merchant to register a device against.
            //
            // KNOWN LIMIT, and it is a deliberate trade rather than an oversight: a local,
            // unclaimed shop has NO AUTHENTICATION AT THE TILL AT ALL. Anyone who sits at that
            // PC is the owner. That is the only way a shop with no account and no network can
            // start selling at all, and it is why the claim exists - the claim is what gives
            // the shop a platform identity, a device credential and a roster. Do not read
            // "offline registration" as "the local till is authenticated": it is not, and
            // nothing on the device can make it so while the roster is a plain local file.
            if (shop != null && !LocalShopStore.IsLocalId(shop.Id))
                main.AttachStaff(BuildStaffSwitch(accounts, shop, activation.ScopeDirFor(shop.Id)));
            MainWindow = main;
            main.Show();
        }

        /// <summary>
        /// "نقل بيانات المتجر المحلي": a standalone buyer who becomes a merchant
        /// is asked ONCE whether to bring the local till's sales history,
        /// queued offline sales and items into the new shop. Never automatic -
        /// it moves money history - and it refuses rather than half-does when
        /// the shop already holds data or a scope cannot be read.
        /// </summary>
        private static void OfferLocalDataAdoption(string rootDir, AccountContext accounts,
            AccountContext.ShopProfile shop)
        {
            var localId = LocalDataAdoption.LocalMerchantId(accounts.Session.UserId);
            var plan = LocalDataAdoption.Inspect(rootDir, localId, shop.Id, PosConfig.BuildFlavor);
            if (plan == null || !plan.HasAnything) return;
            if (plan.Blocker != null)
            {
                MessageBox.Show(
                    "توجد بيانات كاشير على هذا الجهاز من قبل أن يصبح الحساب متجراً، ولا يمكن نقلها تلقائياً: " +
                    AdoptionBlockerText(plan.Blocker) + ".\nاتصل بالدعم قبل بدء البيع في المتجر.",
                    "دلوقتي كاشير", MessageBoxButton.OK, MessageBoxImage.Warning);
                return;
            }
            var answer = MessageBox.Show(
                "وجدنا بيانات كاشير على هذا الجهاز من قبل إنشاء المتجر:\n" +
                "• " + plan.SalesRows + " فاتورة\n" +
                "• " + plan.Products + " صنف\n" +
                "• " + plan.PendingOps + " عملية لم تُرفع بعد\n\n" +
                "هل ننقلها إلى بيانات المتجر الآن؟",
                "نقل بيانات المتجر المحلي", MessageBoxButton.YesNo, MessageBoxImage.Question);
            if (answer != MessageBoxResult.Yes)
            {
                LocalDataAdoption.MarkDeclined(plan); // asked once, not every launch
                return;
            }
            try
            {
                var result = LocalDataAdoption.Adopt(plan);
                var published = PublishLocalItems(accounts, shop, plan.ToScopeDir);
                MessageBox.Show(
                    "تم النقل: " + result.SalesRows + " فاتورة" +
                    (result.RewrittenOps > 0 ? " و" + result.RewrittenOps + " عملية ستُرفع للمتجر" : "") +
                    (published > 0 ? " و" + published + " صنف أُضيف للمتجر" : "") + ".",
                    "دلوقتي كاشير", MessageBoxButton.OK, MessageBoxImage.Information);
            }
            catch (Exception ex)
            {
                MessageBox.Show("تعذر نقل البيانات: " + ex.Message,
                    "دلوقتي كاشير", MessageBoxButton.OK, MessageBoxImage.Error);
            }
        }

        /// <summary>
        /// Create every item that still has a local-only id under the real shop
        /// and re-key the cache. Returns how many made it. An item that cannot
        /// reach the server keeps its local id and is retried on the next launch.
        /// </summary>
        private static int PublishLocalItems(AccountContext accounts, AccountContext.ShopProfile shop, string scopeDir)
        {
            try
            {
                var path = Path.Combine(scopeDir, "products.db");
                if (!File.Exists(path)) return 0;
                using (var cache = new RetailCatalogCache(path))
                {
                    if (LocalDataAdoption.UnpublishedProducts(cache).Count == 0) return 0;
                    var creator = new ProductCreator(accounts.Rpc, shop.Id, localOnly: false);
                    return RunBlocking(LocalDataAdoption.PublishUnpublishedAsync(cache,
                        p => creator.CreateAsync(cache, p.Name, p.NameAr, p.Price,
                            (int)(p.Stock ?? 0), p.Barcode)), 30);
                }
            }
            catch
            {
                return 0; // the items stay local and sellable; retry next launch
            }
        }

        /// <summary>
        /// A shop registered on this PC, in the shape the rest of startup already reads.
        /// Its id is local, so everything downstream treats it as local-only: nothing is
        /// pushed or pulled until the claim gives it a platform id.
        /// </summary>
        private static AccountContext.ShopProfile LocalShopProfile(LocalShop local)
        {
            return new AccountContext.ShopProfile
            {
                Id = local.Id,
                Name = local.Name,
                Type = local.Type,
            };
        }

        private static string AdoptionBlockerText(string blocker)
        {
            switch (blocker)
            {
                case "SHOP_HAS_DATA": return "المتجر فيه بيانات بالفعل";
                case "UNREADABLE_LOCAL": return "ملفات الكاشير المحلية غير مقروءة";
                case "UNREADABLE_SHOP": return "ملفات المتجر غير مقروءة";
                default: return blocker;
            }
        }

        /// <summary>
        /// The till's name on the server: this PC's name, trimmed to the 60 characters the
        /// device table allows. The owner can rename it later from the devices screen; an
        /// already registered till just loads the name it stored.
        /// </summary>
        /// <summary>
        /// The till's staff switch: one manager for the whole run, the cached roster (and a
        /// server refresh when the connection allows), and the device the server demands
        /// before a staff session may push or close.
        /// </summary>
        private static StaffSwitch BuildStaffSwitch(AccountContext accounts, AccountContext.ShopProfile shop, string scopeDir)
        {
            var cache = new Delwaqty.Pos.Core.Staff.StaffRosterCache(scopeDir);
            var manager = Delwaqty.Pos.Core.Staff.StaffSessionFactory.Create(
                PosConfig.SupabaseUrl, PosConfig.SupabaseAnonKey, () => cache.Load());
            // The offline path: the roster this PC already holds, and the sealed verifier.
            // Without it the sign-in dialog had one answer for a dead network - "find a
            // connection" - on a machine that could already prove the password.
            var offlineSignIn = new Delwaqty.Pos.Core.Staff.OfflineStaffSignIn(
                () => cache.Load(),
                new Delwaqty.Pos.Core.Staff.OfflineStaffStore(
                    Delwaqty.Pos.Core.Staff.OfflineStaffStore.PathFor(scopeDir),
                    Delwaqty.Pos.Core.Protection.LocalProtector.ForPurpose("staff-offline")));
            // Which roster files this PC has, and whether the one it trusts verifies. Read
            // once at startup: the state is about the files on disk, not about the network.
            // The epoch is 1 until a rotation mechanism exists; the field is here so that
            // mechanism is a change of value rather than a change of format.
            Delwaqty.Pos.Core.Staff.RosterFilesState rosterState;
            try
            {
                var deviceProtector = Delwaqty.Pos.Core.Protection.LocalProtector.ForPurpose("device-cred");
                var credPath = Path.Combine(accounts.DataDir, "device.cred");
                var sealedRoster = new Delwaqty.Pos.Core.Staff.SealedRosterStore(
                    Delwaqty.Pos.Core.Staff.SealedRosterStore.PathFor(scopeDir),
                    Delwaqty.Pos.Core.Protection.LocalProtector.ForPurpose("staff-roster"),
                    () =>
                    {
                        var cred = Delwaqty.Pos.Core.Staff.DeviceCredentialStore.Load(credPath, deviceProtector, out _);
                        return cred == null ? null : cred.Secret;
                    });
                var device = Delwaqty.Pos.Core.Staff.DeviceCredentialStore.Load(credPath, deviceProtector, out _);
                rosterState = sealedRoster.LoadOrMigrateFromLegacy(
                    Delwaqty.Pos.Core.Staff.OfflineStaffStore.PathFor(scopeDir),
                    shop.Id, device == null ? "" : device.DeviceId, 1).FilesState;
            }
            catch (Exception)
            {
                // A roster that could not be read at all is treated as one that does not
                // verify: the safe direction is to refuse staff sign-in, not to open as if
                // the staff were known.
                rosterState = Delwaqty.Pos.Core.Staff.RosterFilesState.SealedRejected;
            }
            return new StaffSwitch(manager, cache,
                () => accounts.RefreshStaffRosterAsync(shop.Id, DeviceNameForThisPc(), null, scopeDir),
                () => accounts.EnsureDeviceAsync(shop.Id, DeviceNameForThisPc(), null),
                shop.Id,
                (username, password) => offlineSignIn.SignIn(username, password, DateTimeOffset.UtcNow),
                rosterState);
        }

        /// <summary>The same name with a short machine suffix, for a name another till already took.</summary>
        private static string DeviceNameWithSuffix()
        {
            var baseName = DeviceNameForThisPc();
            var suffix = "";
            try
            {
                using (var key = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Cryptography"))
                    suffix = key == null ? "" : (key.GetValue("MachineGuid") as string) ?? "";
            }
            catch { }
            suffix = new string((suffix ?? "").Replace("-", "").ToCharArray(), 0,
                                Math.Min(6, (suffix ?? "").Replace("-", "").Length));
            if (suffix.Length == 0) suffix = Guid.NewGuid().ToString("N").Substring(0, 6);
            var name = (baseName + "-" + suffix).Trim();
            return name.Length > 60 ? name.Substring(0, 60) : name;
        }

        private static string DeviceNameForThisPc()
        {
            var name = "";
            try { name = Environment.MachineName ?? ""; } catch { }
            name = name.Trim();
            if (name.Length == 0) name = "كاشير";
            return name.Length > 60 ? name.Substring(0, 60) : name;
        }

        /// <summary>A till that cannot register is worth one message, never a dead app.</summary>
        private static void ShowDeviceRegistrationProblem(string message)
        {
            if (string.IsNullOrEmpty(message)) return;
            System.Windows.MessageBox.Show(message, "دلوقتي كاشير",
                System.Windows.MessageBoxButton.OK, System.Windows.MessageBoxImage.Warning);
        }

        /// <summary>
        /// The in-memory state the till already understands, built from the
        /// account instead of a typed license key.
        /// </summary>
        private static ActivationState BuildAccountState(AccountContext accounts, AccountContext.ShopProfile shop,
            ActivationService activation, string shopLinkError)
        {
            var sub = accounts.Subscription;
            var lifetime = sub != null && (sub.Lifetime || sub.IsOwnerExempt);
            // One paid level (owner decision, Dec 3 2026 12:00): pro is
            // informational only and must never gate a feature.
            var entitled = sub != null && sub.Entitled;
            // One adapter for both vocabularies (see AccountStatusMap): a
            // failed read and an answer this build cannot interpret keep the
            // till selling; only a definite "no" carries "none" through, and
            // the startup gate has already sent that case to the buy screen.
            var status = AccountStatusMap.From(sub);
            return new ActivationState
            {
                LicenseKey = null,
                Plan = sub == null ? null : sub.Plan,
                Pro = entitled,
                Status = status,
                ExpiresAt = lifetime ? (DateTimeOffset?)null : (sub == null ? null : sub.ExpiresAt),
                MerchantId = shop != null ? shop.Id : "local-" + (accounts.Session == null ? "account" : accounts.Session.UserId),
                MerchantName = shop != null ? shop.Name : "كاشيري",
                MerchantType = shop != null ? shop.Type : null,
                MerchantPhone = shop != null ? shop.Phone : null,
                MerchantAddress = shop != null ? shop.Address : null,
                DeviceId = activation.LocalDeviceId,
                ValidatedAtUtc = DateTimeOffset.UtcNow,
                Flavor = PosConfig.BuildFlavor,
                // A shop registered on this PC is not a linked shop: its id is local, the
                // platform has never heard of it, and nothing may be pushed or pulled until
                // the claim gives it a real id. Same meaning as the standalone buyer, and
                // the same queue: sales stay on the device and are adopted on the claim.
                LocalOnly = shop == null || LocalShopStore.IsLocalId(shop.Id),
                ShopLinkError = shop == null ? shopLinkError : null,
            };
        }

        /// <summary>
        /// Wait for a startup network step with a bound, so a dead connection
        /// never hangs the splash. Every callee returns a failure value instead
        /// of throwing.
        /// </summary>
        private static T RunBlocking<T>(System.Threading.Tasks.Task<T> task, int seconds)
        {
            try
            {
                if (!task.Wait(TimeSpan.FromSeconds(seconds))) return default(T);
                return task.Result;
            }
            catch
            {
                return default(T);
            }
        }

        private static void RunBlocking(System.Threading.Tasks.Task task, int seconds)
        {
            try { task.Wait(TimeSpan.FromSeconds(seconds)); } catch { }
        }
    }
}
