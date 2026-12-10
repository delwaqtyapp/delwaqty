using System;
using Delwaqty.Pos.Core.Licensing;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The top-bar badge and the 42px strip read the same licence date, so they
    /// must print the same number of days. #1395 fixed the strip to round up;
    /// the badge kept truncating, so a licence with three hours on it read
    /// "0 يوم" at the top of the screen while the strip said one day left and
    /// the till still sold.
    /// </summary>
    public class LicenceBadgeTests
    {
        private static readonly DateTimeOffset Now = new DateTimeOffset(2026, 12, 10, 9, 0, 0, TimeSpan.Zero);

        private static string Badge(TimeSpan untilExpiry, string plan = "trial")
        {
            return StatusStrip.LicenceBadge(false, "active", plan, Now.Add(untilExpiry), Now);
        }

        private static int Strip(TimeSpan untilExpiry)
        {
            return StatusStrip.DaysLeft(Now.Add(untilExpiry), Now).Value;
        }

        [Fact]
        public void The_badge_and_the_strip_agree_at_twenty_nine_point_nine_nine_days()
        {
            var until = TimeSpan.FromDays(29.99);
            Assert.Equal(30, Strip(until));
            Assert.Contains("(30 يوم)", Badge(until));
        }

        [Fact]
        public void The_badge_and_the_strip_agree_at_three_hours()
        {
            var until = TimeSpan.FromHours(3);
            Assert.Equal(1, Strip(until));
            Assert.Contains("(1 يوم)", Badge(until));
            Assert.DoesNotContain("(0 يوم)", Badge(until));
        }

        [Fact]
        public void At_the_expiry_instant_the_badge_says_grace_and_not_zero_days()
        {
            Assert.Equal(0, Strip(TimeSpan.Zero));
            Assert.Contains("فترة سماح", Badge(TimeSpan.Zero));
            Assert.DoesNotContain("0 يوم", Badge(TimeSpan.Zero));
        }

        [Fact]
        public void A_licence_that_ran_out_three_hours_ago_is_grace_not_zero_days()
        {
            Assert.Contains("فترة سماح", Badge(TimeSpan.FromHours(-3)));
        }

        [Fact]
        public void The_badge_prints_exactly_the_strips_number_at_every_offset()
        {
            // The disagreement was one day wide, so one example would not have
            // caught it in every state the strip can be in.
            foreach (var hours in new[] { 1.0, 3.0, 23.5, 24.0, 25.0, 71.9, 719.9 })
            {
                var until = TimeSpan.FromHours(hours);
                var strip = Strip(until);
                Assert.Contains("(" + strip + " يوم)", Badge(until));
            }
        }

        [Fact]
        public void No_date_and_a_locked_licence_keep_their_own_words()
        {
            Assert.Equal("مفعل", StatusStrip.LicenceBadge(false, "active", "core_quarterly", null, Now));
            Assert.Equal("موقوف ⛔", StatusStrip.LicenceBadge(true, "suspended", "trial", Now.AddDays(5), Now));
            Assert.Equal("منتهي ⛔", StatusStrip.LicenceBadge(true, "none", "trial", null, Now));
        }
    }
}
