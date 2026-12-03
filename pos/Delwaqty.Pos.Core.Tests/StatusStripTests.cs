using System;
using Delwaqty.Pos.Core.Licensing;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class StatusStripTests
    {
        private static StripState Decide(bool blocked = false, string reason = null, double? sinceDays = 0.5,
            int? daysLeft = 60, int renewDays = 7, int syncDays = 3, int hardStop = 5,
            bool licenceLocked = false, string licenceStatus = "active")
        {
            return StatusStrip.Decide(blocked, reason, licenceLocked, licenceStatus,
                sinceDays.HasValue ? TimeSpan.FromDays(sinceDays.Value) : (TimeSpan?)null,
                daysLeft, renewDays, syncDays, hardStop);
        }

        [Fact]
        public void A_quiet_day_shows_nothing_at_all()
        {
            var strip = Decide();
            Assert.Equal(StripKind.None, strip.Kind);
            Assert.False(strip.IsVisible);
            Assert.Null(StatusStrip.Colour(strip.Kind));
        }

        [Fact]
        public void A_stopped_clock_outranks_everything()
        {
            var strip = Decide(blocked: true, reason: "CLOCK_ROLLBACK", sinceDays: 9, daysLeft: 1);
            Assert.Equal(StripKind.ClockStopped, strip.Kind);
            Assert.Contains("ساعة الجهاز", strip.Text);
            Assert.Equal("مزامنة دلوقتي", strip.Action);
            Assert.Equal(StatusStrip.Red, StatusStrip.Colour(strip.Kind));
            Assert.True(StatusStrip.DarkText(strip.Kind));
        }

        [Fact]
        public void A_stopped_licence_without_a_date_explains_itself_before_anything_else()
        {
            // #1393: locked with nothing to count down still has to say why.
            var suspended = Decide(licenceLocked: true, licenceStatus: "suspended", sinceDays: 9, daysLeft: 1);
            Assert.Equal(StripKind.LicenceStopped, suspended.Kind);
            Assert.Contains("موقوف", suspended.Text);
            Assert.Equal("افتح الاشتراك", suspended.Action);
            Assert.Equal(StatusStrip.Red, StatusStrip.Colour(suspended.Kind));

            Assert.Contains("ملغي", Decide(licenceLocked: true, licenceStatus: "revoked").Text);
            Assert.Contains("مش متأكدين", Decide(licenceLocked: true, licenceStatus: "weird").Text);
        }

        [Fact]
        public void A_lapsed_subscription_reads_as_a_renewal_not_as_doubt()
        {
            // #1395: the most common mid-session lock is the subscription simply
            // ending, and it must never be explained as "we are not sure".
            var expired = Decide(licenceLocked: true, licenceStatus: "expired", daysLeft: -1);
            Assert.Equal(StripKind.LicenceStopped, expired.Kind);
            Assert.Contains("خلص", expired.Text);
            Assert.Equal("جدّد من هنا", expired.Action);

            var none = Decide(licenceLocked: true, licenceStatus: "none");
            Assert.Contains("مفيش اشتراك", none.Text);
            Assert.Equal("جدّد من هنا", none.Action);

            // A suspension is not a renewal: open it and look.
            Assert.Equal("افتح الاشتراك", Decide(licenceLocked: true, licenceStatus: "suspended").Action);
        }

        [Fact]
        public void Days_left_rounds_up_so_under_a_day_is_not_zero()
        {
            // #1395: three hours left is one day left, matching the server.
            var now = new DateTimeOffset(2026, 12, 3, 12, 0, 0, TimeSpan.Zero);
            Assert.Equal(1, StatusStrip.DaysLeft(now.AddHours(3), now));
            Assert.Equal(1, StatusStrip.DaysLeft(now.AddHours(24), now));
            Assert.Equal(2, StatusStrip.DaysLeft(now.AddHours(25), now));
            Assert.Equal(0, StatusStrip.DaysLeft(now.AddHours(-3), now));
            Assert.Null(StatusStrip.DaysLeft(null, now));
        }

        [Fact]
        public void The_countdown_edges_say_the_right_thing()
        {
            // #1395 edges, pinned per review: +23h is still one day left, and a
            // past date is zero days with the ended wording - never a countdown.
            var now = new DateTimeOffset(2026, 12, 3, 12, 0, 0, TimeSpan.Zero);

            var soon = StatusStrip.DaysLeft(now.AddHours(23), now);
            Assert.Equal(1, soon);
            Assert.Contains("باقي يوم واحد", Decide(daysLeft: soon, renewDays: 7).Text);

            var past = StatusStrip.DaysLeft(now.AddHours(-5), now);
            Assert.Equal(0, past);
            var strip = Decide(daysLeft: past, renewDays: 7);
            Assert.Equal(StripKind.Renewal, strip.Kind);
            Assert.Contains("خلص", strip.Text);
            Assert.DoesNotContain("باقي", strip.Text);
        }

        [Fact]
        public void A_stopped_clock_outranks_a_stopped_licence()
        {
            var strip = Decide(blocked: true, reason: "CLOCK_ROLLBACK", licenceLocked: true, licenceStatus: "suspended");
            Assert.Equal(StripKind.ClockStopped, strip.Kind);
        }

        [Fact]
        public void An_untrusted_clock_never_claims_a_number_of_days()
        {
            // #1394: the wording comes from LockCopy, so NO_TRUSTED_TIME says
            // "we have not checked yet" instead of "it has been 5 days".
            var strip = Decide(blocked: true, reason: "NO_TRUSTED_TIME");
            Assert.Equal(StripKind.ClockStopped, strip.Kind);
            Assert.DoesNotContain("بقاله", strip.Text);
            Assert.Contains("لسه", LockCopy.Reason("NO_TRUSTED_TIME"));
        }

        [Fact]
        public void A_late_sync_outranks_the_renewal_but_keeps_its_own_number()
        {
            var strip = Decide(sinceDays: 4, daysLeft: 2);
            Assert.Equal(StripKind.SyncOverdue, strip.Kind);
            Assert.Contains("توصل البرنامج بالإنترنت", strip.Text);
            Assert.Equal("اتصال دلوقتي", strip.Action);
            Assert.Equal("آخر اتصال بالسيرفر: 4 أيام", strip.Meta);
            Assert.Equal(StatusStrip.Orange, StatusStrip.Colour(strip.Kind));
        }

        [Fact]
        public void A_never_synced_till_is_overdue_not_quiet()
        {
            var strip = Decide(sinceDays: null);
            Assert.Equal(StripKind.SyncOverdue, strip.Kind);
            Assert.Equal("لسه ما اتصلش بالسيرفر", strip.Meta);
        }

        [Fact]
        public void The_renewal_line_counts_down_from_the_server_window()
        {
            var strip = Decide(sinceDays: 0.5, daysLeft: 5, renewDays: 7);
            Assert.Equal(StripKind.Renewal, strip.Kind);
            Assert.Contains("باقي 5 أيام", strip.Text);
            Assert.Equal("جدّد من هنا", strip.Action);
            Assert.Equal(StatusStrip.Gold, StatusStrip.Colour(strip.Kind));

            Assert.Equal(StripKind.Renewal, Decide(daysLeft: 7, renewDays: 7).Kind);
            Assert.Equal(StripKind.None, Decide(daysLeft: 8, renewDays: 7).Kind);
        }

        [Fact]
        public void An_expired_subscription_says_so_instead_of_counting_down()
        {
            var strip = Decide(daysLeft: 0, renewDays: 7);
            Assert.Equal(StripKind.Renewal, strip.Kind);
            Assert.Contains("خلص", strip.Text);
            Assert.DoesNotContain("باقي", strip.Text);
        }

        [Fact]
        public void A_lifetime_or_owner_licence_never_asks_for_a_renewal()
        {
            var strip = Decide(daysLeft: null, sinceDays: 0.5);
            Assert.Equal(StripKind.None, strip.Kind);
        }

        [Fact]
        public void One_day_offline_is_reassurance_not_a_warning()
        {
            var strip = Decide(sinceDays: 1.4, daysLeft: 60);
            Assert.Equal(StripKind.OfflineFine, strip.Kind);
            Assert.Contains("شغال عادي", strip.Text);
            Assert.Null(strip.Action);
            Assert.Equal(StatusStrip.Blue, StatusStrip.Colour(strip.Kind));
        }

        [Fact]
        public void The_strip_never_prints_a_price()
        {
            foreach (var strip in new[]
            {
                Decide(blocked: true, reason: "OFFLINE_LIMIT"),
                Decide(licenceLocked: true, licenceStatus: "suspended"),
                Decide(sinceDays: 4),
                Decide(daysLeft: 3),
                Decide(sinceDays: 1.5),
            })
            {
                Assert.DoesNotContain("جنيه", strip.Text ?? "");
                Assert.DoesNotContain("3999", strip.Text ?? "");
                Assert.DoesNotContain("100", strip.Text ?? "");
            }
        }

        [Fact]
        public void The_days_are_the_servers_numbers()
        {
            // renew_banner_days and sync_every_days come from cashier_public_config.
            Assert.Equal(StripKind.SyncOverdue, Decide(sinceDays: 2, syncDays: 2).Kind);
            Assert.Equal(StripKind.OfflineFine, Decide(sinceDays: 2, syncDays: 3, daysLeft: 60).Kind);
            Assert.Contains("باقي 3 أيام", Decide(daysLeft: 3, renewDays: 10).Text);
        }
    }
}
