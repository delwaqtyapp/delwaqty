using System;
using Delwaqty.Pos.Core.Licensing;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The paused-by-admin lock (approved mockup, Dec 3 2026). The card has to
    /// tell the cashier that an admin paused the account, who did it, and that
    /// nothing of theirs was lost - without ever suggesting they can fix it.
    /// </summary>
    public sealed class LockPausedTests
    {
        [Fact]
        public void The_paused_card_never_offers_a_renewal()
        {
            Assert.DoesNotContain("جدّد", LockCopy.PausedTitle + LockCopy.PausedSub + LockCopy.PausedNote);
            Assert.Equal("كلم الدعم", LockCopy.PausedPrimary);
        }

        [Fact]
        public void The_cashier_is_told_the_program_opens_by_itself()
        {
            Assert.Contains("بيفتح لوحده", LockCopy.PausedNote);
            Assert.Contains("محفوظة", LockCopy.PausedNote);
        }

        [Fact]
        public void Who_paused_it_reads_as_a_sentence()
        {
            Assert.Equal(
                "إيقاف بواسطة إدارة كاشير دلوقتي · 3 ديسمبر 2026 · 3:20 م",
                LockCopy.PausedWho("إدارة كاشير دلوقتي", "3 ديسمبر 2026 · 3:20 م"));
            Assert.Equal("إيقاف بواسطة إدارة كاشير دلوقتي", LockCopy.PausedWho("  ", " "));
        }

        [Fact]
        public void Syncing_does_not_pretend_to_lift_a_pause()
        {
            Assert.Contains("لسه موقوف", LockCopy.StillPaused);
            Assert.DoesNotContain("بعد ما تتأكد من الإنترنت", LockCopy.StillPaused);
        }
    }
}
