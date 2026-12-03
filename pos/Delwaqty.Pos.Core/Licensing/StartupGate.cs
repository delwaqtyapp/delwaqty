using System;
using Delwaqty.Pos.Core.Time;

namespace Delwaqty.Pos.Core.Licensing
{
    /// <summary>Which screen the cashier must show at startup.</summary>
    public enum StartupScreen
    {
        /// <summary>No signed-in account: the login / create-account screen.</summary>
        Login = 0,
        /// <summary>Signed in, but the clock says the app must sync online first.</summary>
        BlockedOffline = 1,
        /// <summary>Signed in with no subscription: the buy-the-program screen.</summary>
        BuyProgram = 2,
        /// <summary>Signed in and entitled: the till.</summary>
        Main = 3,
    }

    public sealed class StartupDecision
    {
        public StartupScreen Screen;
        /// <summary>Machine reason for logs and tests.</summary>
        public string Reason;
        /// <summary>True only on Main: selling is allowed.</summary>
        public bool AllowSelling;
        /// <summary>Show the "sync in N days" banner (sync due, still usable).</summary>
        public bool ShowSyncBanner;
        /// <summary>Show the renew banner (subscription ends soon or has ended).</summary>
        public bool ShowRenewBanner;
        /// <summary>The owner: never ask for a code, never show the buy screen.</summary>
        public bool OwnerExempt;
    }

    /// <summary>
    /// The startup rules in one tested place (owner voice notes, Dec 2 2026):
    ///  - an account is required to use the cashier at all;
    ///  - the platform owner is exempt and is never asked for a code;
    ///  - the clock is the server's, so a hard stop, a tampered clock or a
    ///    machine that never synced must reach the server before it opens;
    ///  - a signed-in buyer with no subscription sees the buy screen, which
    ///    carries the payment steps, the support contact and the code field.
    ///
    /// A failed subscription read must not lock a paying customer out: when
    /// the clock still allows offline use, the app opens with a warning
    /// instead of guessing that the subscription is gone (owner decision,
    /// Dec 3 2026 12:00: never stop a sale over connectivity). Only the clock
    /// can close the till, and only a definite "no" from the server can show
    /// the buy screen.
    /// </summary>
    public static class StartupGate
    {
        /// <summary>How many days before expiry the renew banner starts, when the server sends no number.</summary>
        public const int DefaultRenewBannerDays = 7;

        /// <param name="renewBannerDays">
        /// Days before expiry at which the renew banner appears. Comes from the
        /// server catalog (renew_banner_days), so the owner can change it
        /// without a release.
        /// </param>
        public static StartupDecision Decide(bool hasSession, ClockDecision clock, SubscriptionInfo subscription,
            int renewBannerDays = DefaultRenewBannerDays)
        {
            if (renewBannerDays <= 0) renewBannerDays = DefaultRenewBannerDays;
            if (!hasSession)
                return new StartupDecision { Screen = StartupScreen.Login, Reason = "NO_SESSION" };

            if (clock == null || !clock.AllowUse)
            {
                return new StartupDecision
                {
                    Screen = StartupScreen.BlockedOffline,
                    // One vocabulary with ClockDecision.Reason: "NO_CLOCK" was a
                    // second name for the same case and LockCopy no longer has a
                    // branch for it (#1394).
                    Reason = clock == null ? "NO_TRUSTED_TIME" : clock.Reason,
                };
            }

            var banner = clock.Status == ClockStatus.SyncDue;

            if (subscription == null)
            {
                // Could not read the subscription (offline / server trouble).
                return new StartupDecision
                {
                    Screen = StartupScreen.Main,
                    Reason = "SUBSCRIPTION_UNKNOWN",
                    AllowSelling = true,
                    ShowSyncBanner = banner,
                    ShowRenewBanner = true,
                };
            }

            if (subscription.IsOwnerExempt)
            {
                return new StartupDecision
                {
                    Screen = StartupScreen.Main,
                    Reason = "OWNER_EXEMPT",
                    AllowSelling = true,
                    ShowSyncBanner = banner,
                    OwnerExempt = true,
                };
            }

            if (subscription.IsActive)
            {
                var renew = subscription.DaysLeft.HasValue && subscription.DaysLeft.Value <= renewBannerDays;
                return new StartupDecision
                {
                    Screen = StartupScreen.Main,
                    Reason = renew ? "ACTIVE_ENDING" : "ACTIVE",
                    AllowSelling = true,
                    ShowSyncBanner = banner,
                    ShowRenewBanner = renew,
                };
            }

            if (subscription.IsDenied)
            {
                // A definite no from the server: no subscription, expired past
                // its grace, suspended or revoked. The shop sees the buy screen.
                return new StartupDecision
                {
                    Screen = StartupScreen.BuyProgram,
                    Reason = subscription.IsNone ? "NO_SUBSCRIPTION" : "SUBSCRIPTION_" + (subscription.NormalizedStatus ?? "UNKNOWN").ToUpperInvariant(),
                    ShowSyncBanner = banner,
                };
            }

            // Anything else is an answer this build cannot interpret (a status
            // added on the server later, a half-written row). That is a
            // verification failure, not a "no": the owner's decision of Dec 3
            // 2026 12:00 is that the shop keeps selling whenever the clock is
            // in sync, so never close a till over a word we do not know.
            return new StartupDecision
            {
                Screen = StartupScreen.Main,
                Reason = "SUBSCRIPTION_UNRECOGNISED",
                AllowSelling = true,
                ShowSyncBanner = banner,
                ShowRenewBanner = true,
            };
        }
    }
}
