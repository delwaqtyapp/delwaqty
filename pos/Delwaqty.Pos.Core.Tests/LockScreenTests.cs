using System;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Theme;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The approved lock screen (Dec 3 2026): both themes follow the Windows
    /// app theme, and the words on the screen come from one place.
    /// </summary>
    public sealed class LockScreenTests
    {
        [Fact]
        public void The_cashier_follows_the_windows_app_theme()
        {
            Assert.Equal(AppTheme.Light, WindowsTheme.Resolve(1));
            Assert.Equal(AppTheme.Dark, WindowsTheme.Resolve(0));
        }

        [Fact]
        public void An_unreadable_theme_falls_back_to_the_brand_look()
        {
            // Windows 7, a fresh profile, a locked-down PC: no value to read.
            Assert.Equal(AppTheme.Dark, WindowsTheme.Resolve(null));
            Assert.Equal(AppTheme.Dark, WindowsTheme.Resolve(7));
        }

        [Fact]
        public void Each_clock_reason_gets_its_own_line()
        {
            Assert.Contains("ساعة الجهاز", LockCopy.Reason("CLOCK_ROLLBACK"));
            Assert.Contains("من غير اتصال", LockCopy.Reason("OFFLINE_LIMIT"));
            Assert.Contains("لسه ما اتأكدش", LockCopy.Reason("NO_TRUSTED_TIME"));
            Assert.Equal(LockCopy.Reason("WHATEVER"), LockCopy.Reason(null));
            Assert.NotEqual(LockCopy.Strip("CLOCK_ROLLBACK"), LockCopy.Strip("OFFLINE_LIMIT"));
        }

        [Fact]
        public void The_screen_says_how_long_since_the_last_good_sync()
        {
            Assert.Contains("4 يوم", LockCopy.LastSync(TimeSpan.FromDays(4.2)));
            Assert.Contains("6 ساعة", LockCopy.LastSync(TimeSpan.FromHours(6)));
            Assert.Contains("دقايق", LockCopy.LastSync(TimeSpan.FromMinutes(20)));
            Assert.Contains("لسه", LockCopy.LastSync(null));
        }

        [Fact]
        public void The_support_number_is_the_only_contact_on_the_screen()
        {
            Assert.Contains("01555570885", LockCopy.Help("01555570885"));
            Assert.DoesNotContain("0155", LockCopy.Help(null));
            Assert.Contains("الدعم", LockCopy.Help(null));
        }

        [Fact]
        public void The_offline_line_uses_the_server_limit_not_a_constant()
        {
            // #1382: offline_hard_stop_days is server config; the copy follows it.
            Assert.Contains("3 أيام", LockCopy.AlsoOffline(3));
            Assert.Contains("5 أيام", LockCopy.AlsoOffline(5));
            Assert.Contains("يوم واحد", LockCopy.AlsoOffline(1));
            Assert.Contains("يومين", LockCopy.AlsoOffline(2));
            Assert.Contains("14 يوم", LockCopy.AlsoOffline(14));
            Assert.DoesNotContain("5", LockCopy.AlsoOffline(3));
            // No catalog yet: say "a while" rather than invent a number.
            Assert.Contains("فترة", LockCopy.AlsoOffline(0));
        }

        [Fact]
        public void The_reason_carries_the_number_and_the_other_line_does_not_repeat_it()
        {
            // #1386: the reason says how long; the "أو:" line is the OTHER way in.
            Assert.Contains("7 أيام", LockCopy.Reason("OFFLINE_LIMIT", 7));
            Assert.DoesNotContain("من غير اتصال", LockCopy.OtherWay("OFFLINE_LIMIT", 7));
            Assert.Contains("ساعة الجهاز", LockCopy.OtherWay("OFFLINE_LIMIT", 7));
            Assert.Contains("من غير اتصال", LockCopy.OtherWay("CLOCK_ROLLBACK", 7));
            Assert.Contains("7 أيام", LockCopy.OtherWay("CLOCK_ROLLBACK", 7));
            // Unknown catalog still reads as prose, not as a fake number.
            Assert.Contains("فترة", LockCopy.Reason("OFFLINE_LIMIT", 0));
        }

        [Fact]
        public void The_screen_never_claims_data_was_lost()
        {
            Assert.Contains("مفيش أي بيانات ضاعت", LockCopy.NothingLost);
        }
    }
}
