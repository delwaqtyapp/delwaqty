using System;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Time;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// #1360: the fail-open policy must not live in two vocabularies that drift.
    /// StartupGate decides which screen, LicenseGuard decides whether a sale is
    /// allowed; this walks every status through both and demands one verdict.
    /// #1359: a just-redeemed code must open the till without waiting for a
    /// second read.
    /// </summary>
    public sealed class AccountStatusMapTests
    {
        private static ClockDecision Ok
        {
            get { return new ClockDecision { Status = ClockStatus.Ok, AllowUse = true, Reason = "OK" }; }
        }

        private static PosMode Guard(string status, DateTimeOffset? expires)
        {
            return LicenseGuard.Evaluate(new ActivationState
            {
                LicenseKey = "k",
                Status = status,
                ExpiresAt = expires,
                ValidatedAtUtc = DateTimeOffset.UtcNow,
            }, DateTimeOffset.UtcNow);
        }

        [Theory]
        [InlineData("active")]
        [InlineData("owner_exempt")]
        [InlineData("none")]
        [InlineData("expired")]
        [InlineData("suspended")]
        [InlineData("revoked")]
        [InlineData("cancelled")]
        [InlineData(" suspended ")]
        [InlineData("  none")]
        [InlineData("\texpired\n")]
        [InlineData("  ACTIVE  ")]
        [InlineData("   ")]
        [InlineData("mystery_new_status")]
        [InlineData("")]
        [InlineData(null)]
        public void The_gate_and_the_guard_reach_the_same_verdict(string status)
        {
            var sub = new SubscriptionInfo { Status = status };
            var gate = StartupGate.Decide(true, Ok, sub);
            var mapped = AccountStatusMap.From(sub);
            var guardSells = Guard(mapped, DateTimeOffset.UtcNow.AddDays(30)) != PosMode.Locked;

            Assert.Equal(gate.AllowSelling, guardSells);
        }

        [Fact]
        public void Stray_whitespace_never_turns_a_no_into_an_unknown()
        {
            Assert.True(new SubscriptionInfo { Status = " suspended " }.IsDenied);
            Assert.True(new SubscriptionInfo { Status = "\nrevoked\t" }.IsDenied);
            Assert.True(new SubscriptionInfo { Status = "  active " }.IsActive);
            Assert.True(new SubscriptionInfo { Status = " owner_exempt\n" }.IsOwnerExempt);
            Assert.False(new SubscriptionInfo { Status = "   " }.IsDenied); // blank is still unknown, not a no
        }

        [Fact]
        public void A_failed_read_is_a_failed_read_for_both()
        {
            var gate = StartupGate.Decide(true, Ok, null);
            Assert.True(gate.AllowSelling);
            Assert.NotEqual(PosMode.Locked, Guard(AccountStatusMap.From(null), null));
        }

        [Fact]
        public void A_redeemed_code_opens_the_till_without_a_second_read()
        {
            // #1359: the context still holds the stale "none" from before the
            // code was redeemed. Applying the grant must be enough for the
            // startup gate to open the till, or the shop lands on a locked
            // till until it restarts.
            var stale = new SubscriptionInfo { Status = "none" };
            var res = new ActivationResult
            {
                Ok = true,
                Plan = "core_monthly",
                ExpiresAt = DateTimeOffset.UtcNow.AddDays(30),
            };

            var applied = AccountStatusMap.ApplyActivation(stale, res);

            Assert.Equal("active", applied.Status);
            Assert.Equal("core_monthly", applied.Plan);
            Assert.False(applied.Lifetime);
            Assert.NotNull(applied.ExpiresAt);
            var d = StartupGate.Decide(true, Ok, applied);
            Assert.Equal(StartupScreen.Main, d.Screen);
            Assert.True(d.AllowSelling);
            Assert.NotEqual(PosMode.Locked, Guard(AccountStatusMap.From(applied), applied.ExpiresAt));
        }

        [Fact]
        public void A_lifetime_code_applies_as_lifetime()
        {
            var applied = AccountStatusMap.ApplyActivation(new SubscriptionInfo { Status = "none" },
                new ActivationResult { Ok = true, Plan = "core_lifetime", ExpiresAt = null });
            Assert.True(applied.Lifetime);
            Assert.Null(applied.ExpiresAt);
            Assert.True(StartupGate.Decide(true, Ok, applied).AllowSelling);
        }

        [Fact]
        public void A_failed_redeem_changes_nothing()
        {
            var stale = new SubscriptionInfo { Status = "none" };
            var applied = AccountStatusMap.ApplyActivation(stale,
                new ActivationResult { Ok = false, Reason = "CODE_USED" });
            Assert.Same(stale, applied);
            Assert.Equal("none", applied.Status);
        }
    }
}
