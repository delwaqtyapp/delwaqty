using System;
using System.IO;
using System.Windows;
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
            if (accounts.SignedIn) shop = RunBlocking(accounts.LoadShopAsync(), 10);

            var activation = new ActivationService(rootDir, PosConfig.BuildFlavor);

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
            if (shop != null) PublishLocalItems(accounts, shop, activation.ScopeDirFor(shop.Id));

            var state = BuildAccountState(accounts, shop, activation);
            activation.AdoptAccountState(state);

            var main = new MainWindow(activation, state);
            main.Accounts = accounts;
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
        /// The in-memory state the till already understands, built from the
        /// account instead of a typed license key.
        /// </summary>
        private static ActivationState BuildAccountState(AccountContext accounts, AccountContext.ShopProfile shop,
            ActivationService activation)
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
                LocalOnly = shop == null,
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
