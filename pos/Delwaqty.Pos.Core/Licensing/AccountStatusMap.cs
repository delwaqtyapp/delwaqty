using System;

namespace Delwaqty.Pos.Core.Licensing
{
    /// <summary>
    /// The one adapter between the two status vocabularies in the cashier:
    /// the subscription RPC answers none / active / owner_exempt, while
    /// LicenseGuard thinks in the older activation vocabulary
    /// (active / trial / owner / expired ...). StartupGate decides which
    /// screen, LicenseGuard decides whether a sale is allowed, and both must
    /// reach the same verdict for the same account - so the mapping lives here
    /// once, and a test walks every status through both.
    ///
    /// The policy (owner decisions, Dec 3 2026 12:00): only a definite no from
    /// the server may close the till. A failed read or an answer this build
    /// cannot interpret keeps selling, and the clock gate is what stops a shop
    /// that has been offline too long.
    /// </summary>
    public static class AccountStatusMap
    {
        public const string Owner = "owner";
        public const string Active = "active";
        public const string None = "none";

        /// <summary>The guard status for a subscription answer (null = the read failed).</summary>
        public static string From(SubscriptionInfo sub)
        {
            if (sub == null) return Active;              // unverifiable: keep selling
            if (sub.IsOwnerExempt) return Owner;
            if (sub.IsActive) return Active;
            if (sub.IsDenied) return None;               // a definite no
            return Active;                               // unreadable answer: keep selling
        }

        /// <summary>
        /// Take a successful redemption or activation into a subscription.
        /// The grant RPC is authoritative for what was just bought, so the
        /// caller does not have to wait for a second read before the startup
        /// gate re-decides - that wait is what landed a just-redeemed shop on
        /// a locked till (#1359). The refresh that follows overwrites this
        /// with the server's canonical answer.
        /// </summary>
        public static SubscriptionInfo ApplyActivation(SubscriptionInfo current, ActivationResult res)
        {
            if (res == null || !res.Ok) return current;
            var s = current ?? new SubscriptionInfo();
            var lifetime = res.AlreadyLifetime ||
                string.Equals(res.Plan, "core_lifetime", StringComparison.OrdinalIgnoreCase);
            s.Status = "active";
            if (!string.IsNullOrEmpty(res.Plan)) s.Plan = res.Plan;
            s.Lifetime = lifetime;
            s.ExpiresAt = lifetime ? (DateTimeOffset?)null : (res.ExpiresAt ?? s.ExpiresAt);
            s.SupportUntil = res.SupportUntil ?? s.SupportUntil;
            s.DaysLeft = s.Lifetime || !s.ExpiresAt.HasValue
                ? (int?)null
                : (int)Math.Ceiling((s.ExpiresAt.Value - DateTimeOffset.UtcNow).TotalDays);
            return s;
        }
    }
}
