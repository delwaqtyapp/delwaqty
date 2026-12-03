using System;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Time;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public sealed class StartupGateTests
    {
        private static ClockDecision Clock(ClockStatus status, bool allowUse, string reason)
        {
            return new ClockDecision { Status = status, AllowUse = allowUse, RequireOnlineSync = !allowUse, Reason = reason };
        }

        private static ClockDecision Ok { get { return Clock(ClockStatus.Ok, true, "OK"); } }

        [Fact]
        public void Without_an_account_the_app_shows_login()
        {
            var d = StartupGate.Decide(false, Ok, null);
            Assert.Equal(StartupScreen.Login, d.Screen);
            Assert.False(d.AllowSelling);
        }

        [Fact]
        public void A_signed_in_app_past_the_offline_limit_must_sync_first()
        {
            var d = StartupGate.Decide(true, Clock(ClockStatus.Blocked, false, "OFFLINE_LIMIT"), new SubscriptionInfo { Status = "active" });
            Assert.Equal(StartupScreen.BlockedOffline, d.Screen);
            Assert.False(d.AllowSelling);
            Assert.Equal("OFFLINE_LIMIT", d.Reason);
        }

        [Fact]
        public void A_tampered_clock_blocks_even_an_active_subscription()
        {
            var d = StartupGate.Decide(true, Clock(ClockStatus.Tampered, false, "CLOCK_ROLLBACK"), new SubscriptionInfo { Status = "active" });
            Assert.Equal(StartupScreen.BlockedOffline, d.Screen);
            Assert.Equal("CLOCK_ROLLBACK", d.Reason);
        }

        [Fact]
        public void The_owner_goes_straight_to_the_till_and_is_never_asked_for_a_code()
        {
            var d = StartupGate.Decide(true, Ok, new SubscriptionInfo { Status = "owner_exempt" });
            Assert.Equal(StartupScreen.Main, d.Screen);
            Assert.True(d.OwnerExempt);
            Assert.True(d.AllowSelling);
        }

        [Fact]
        public void An_active_subscription_opens_the_till()
        {
            var d = StartupGate.Decide(true, Ok, new SubscriptionInfo { Status = "active", DaysLeft = 90 });
            Assert.Equal(StartupScreen.Main, d.Screen);
            Assert.False(d.ShowRenewBanner);
        }

        [Fact]
        public void An_ending_subscription_shows_the_renew_banner()
        {
            var d = StartupGate.Decide(true, Ok, new SubscriptionInfo { Status = "active", DaysLeft = 5 });
            Assert.Equal(StartupScreen.Main, d.Screen);
            Assert.True(d.ShowRenewBanner);
        }

        [Fact]
        public void The_renew_banner_window_comes_from_the_server()
        {
            var sub = new SubscriptionInfo { Status = "active", DaysLeft = 10 };
            Assert.False(StartupGate.Decide(true, Ok, sub).ShowRenewBanner);
            Assert.True(StartupGate.Decide(true, Ok, sub, 14).ShowRenewBanner);
            // A nonsense value falls back to the default window.
            Assert.False(StartupGate.Decide(true, Ok, sub, 0).ShowRenewBanner);
        }

        [Fact]
        public void A_buyer_with_no_subscription_sees_the_buy_screen()
        {
            var d = StartupGate.Decide(true, Ok, new SubscriptionInfo { Status = "none" });
            Assert.Equal(StartupScreen.BuyProgram, d.Screen);
            Assert.False(d.AllowSelling);
            Assert.Equal("NO_SUBSCRIPTION", d.Reason);
        }

        [Fact]
        public void Sync_due_opens_the_till_with_a_banner()
        {
            var d = StartupGate.Decide(true, Clock(ClockStatus.SyncDue, true, "SYNC_DUE"),
                new SubscriptionInfo { Status = "active", DaysLeft = 90 });
            Assert.Equal(StartupScreen.Main, d.Screen);
            Assert.True(d.ShowSyncBanner);
        }

        [Fact]
        public void A_failed_subscription_read_does_not_lock_a_paying_customer_out()
        {
            var d = StartupGate.Decide(true, Ok, null);
            Assert.Equal(StartupScreen.Main, d.Screen);
            Assert.True(d.AllowSelling);
            Assert.Equal("SUBSCRIPTION_UNKNOWN", d.Reason);
        }

        [Fact]
        public void A_failed_subscription_read_while_offline_is_still_blocked_by_the_clock()
        {
            var d = StartupGate.Decide(true, Clock(ClockStatus.Blocked, false, "OFFLINE_LIMIT"), null);
            Assert.Equal(StartupScreen.BlockedOffline, d.Screen);
        }

        [Fact]
        public void A_status_this_build_cannot_read_keeps_the_shop_selling()
        {
            // Owner decision, Dec 3 2026 12:00: never stop a sale over
            // connectivity. A status we do not know is a verification failure,
            // not a "no", so the till opens with the renewal warning.
            var d = StartupGate.Decide(true, Ok, new SubscriptionInfo { Status = "mystery_new_plan" });
            Assert.Equal(StartupScreen.Main, d.Screen);
            Assert.True(d.AllowSelling);
            Assert.Equal("SUBSCRIPTION_UNRECOGNISED", d.Reason);
            Assert.True(d.ShowRenewBanner);
        }

        [Theory]
        [InlineData("none")]
        [InlineData("expired")]
        [InlineData("suspended")]
        [InlineData("revoked")]
        [InlineData("cancelled")]
        public void A_definite_no_from_the_server_closes_the_till(string status)
        {
            var d = StartupGate.Decide(true, Ok, new SubscriptionInfo { Status = status });
            Assert.Equal(StartupScreen.BuyProgram, d.Screen);
            Assert.False(d.AllowSelling);
        }

        [Fact]
        public void An_unreadable_status_still_cannot_outrun_the_clock()
        {
            var d = StartupGate.Decide(true, Clock(ClockStatus.Tampered, false, "CLOCK_ROLLBACK"),
                new SubscriptionInfo { Status = "mystery_new_plan" });
            Assert.Equal(StartupScreen.BlockedOffline, d.Screen);
            Assert.False(d.AllowSelling);
        }
    }
}
