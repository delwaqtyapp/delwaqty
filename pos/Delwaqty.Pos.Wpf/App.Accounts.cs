using System;
using System.Windows;
using Delwaqty.Pos.Core.Licensing;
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
                MessageBox.Show(
                    "لازم نتصل بالإنترنت مرة لتحديث الساعة قبل فتح الكاشير.\n\n" +
                    (decision.Reason == "CLOCK_ROLLBACK"
                        ? "تم اكتشاف تغيير في ساعة الجهاز."
                        : "مرت أيام بدون اتصال."),
                    "دلوقتي كاشير", MessageBoxButton.OK, MessageBoxImage.Warning);
                RunBlocking(accounts.SyncNowAsync(), 12);
                decision = accounts.Decide();
                if (decision.Screen == StartupScreen.BlockedOffline)
                {
                    MessageBox.Show(
                        "تعذر ضبط الساعة من الخادم. وصّل الجهاز بالإنترنت ثم افتح البرنامج مرة أخرى.",
                        "دلوقتي كاشير", MessageBoxButton.OK, MessageBoxImage.Error);
                    Shutdown();
                    return;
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
            var state = BuildAccountState(accounts, shop, activation);
            activation.AdoptAccountState(state);

            var main = new MainWindow(activation, state);
            main.Accounts = accounts;
            MainWindow = main;
            main.Show();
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
            return new ActivationState
            {
                LicenseKey = null,
                Plan = sub == null ? null : sub.Plan,
                Pro = sub != null && sub.IsActive,
                Status = sub != null && sub.IsOwnerExempt ? "owner" : "active",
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
