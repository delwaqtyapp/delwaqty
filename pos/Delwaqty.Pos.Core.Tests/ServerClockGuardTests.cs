using System;
using System.IO;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Time;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// Owner anti-crack rules (voice notes, Dec 2 2026): the Windows clock is
    /// never trusted alone, the app syncs every 3 days, refuses to open after
    /// 5 days offline, and a backward clock is treated as tampering.
    /// </summary>
    public sealed class ServerClockGuardTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "clock-" + Guid.NewGuid().ToString("N"));
        private readonly byte[] _key = LocalLicenseSeal.NewDeviceKey();
        private DateTimeOffset _local = new DateTimeOffset(2026, 12, 3, 8, 0, 0, TimeSpan.Zero);
        private TimeSpan _mono = TimeSpan.Zero;

        private ServerClockGuard NewGuard()
        {
            return new ServerClockGuard(_dir, _key, "dev-1", new ClockPolicy(), () => _local, () => _mono);
        }

        private void Advance(TimeSpan by)
        {
            _local = _local.Add(by);
            _mono = _mono.Add(by);
        }

        [Fact]
        public void Fresh_install_must_sync_online_before_it_opens()
        {
            var d = NewGuard().Evaluate();
            Assert.Equal(ClockStatus.NeverSynced, d.Status);
            Assert.False(d.AllowUse);
            Assert.True(d.RequireOnlineSync);
            Assert.Equal("NO_TRUSTED_TIME", d.Reason);
        }

        [Fact]
        public void Inside_the_sync_window_the_app_runs_offline()
        {
            var guard = NewGuard();
            guard.OnSyncSucceeded(_local);
            Advance(TimeSpan.FromDays(1));
            var d = guard.Evaluate();
            Assert.Equal(ClockStatus.Ok, d.Status);
            Assert.True(d.AllowUse);
            Assert.False(d.RequireOnlineSync);
            Assert.InRange(d.SinceSync.TotalHours, 23.9, 24.1);
            Assert.InRange((d.TrustedNowUtc - _local).TotalMinutes, -1, 1);
        }

        [Fact]
        public void Three_days_offline_asks_for_a_sync_but_still_allows_use()
        {
            var guard = NewGuard();
            guard.OnSyncSucceeded(_local);
            Advance(TimeSpan.FromDays(3) + TimeSpan.FromHours(1));
            var d = guard.Evaluate();
            Assert.Equal(ClockStatus.SyncDue, d.Status);
            Assert.True(d.AllowUse);
            Assert.True(d.RequireOnlineSync);
        }

        [Fact]
        public void Five_days_offline_is_a_hard_stop()
        {
            var guard = NewGuard();
            guard.OnSyncSucceeded(_local);
            Advance(TimeSpan.FromDays(5) + TimeSpan.FromHours(1));
            var d = guard.Evaluate();
            Assert.Equal(ClockStatus.Blocked, d.Status);
            Assert.False(d.AllowUse);
            Assert.Equal("OFFLINE_LIMIT", d.Reason);
        }

        [Fact]
        public void A_backward_local_clock_is_tampering()
        {
            var guard = NewGuard();
            guard.OnSyncSucceeded(_local);
            Advance(TimeSpan.FromHours(-3));
            var d = guard.Evaluate();
            Assert.Equal(ClockStatus.Tampered, d.Status);
            Assert.False(d.AllowUse);
            Assert.Equal("CLOCK_ROLLBACK", d.Reason);
        }

        [Fact]
        public void A_forward_jump_only_burns_the_offline_window()
        {
            var guard = NewGuard();
            guard.OnSyncSucceeded(_local);
            _local = _local.Add(TimeSpan.FromDays(10)); // clock pushed forward, stopwatch barely moved
            _mono = _mono.Add(TimeSpan.FromMinutes(5));
            var d = guard.Evaluate();
            Assert.Equal(ClockStatus.Blocked, d.Status);
            Assert.False(d.AllowUse);
        }

        [Fact]
        public void Checkpoints_carry_offline_time_across_a_restart()
        {
            var first = NewGuard();
            first.OnSyncSucceeded(_local);
            Advance(TimeSpan.FromDays(2));
            first.Checkpoint();

            var second = NewGuard(); // new process: stopwatch restarts at the current value
            Advance(TimeSpan.FromDays(1));
            var d = second.Evaluate();
            Assert.Equal(ClockStatus.SyncDue, d.Status);
            Assert.InRange(d.SinceSync.TotalDays, 2.99, 3.01);
        }

        [Fact]
        public void Two_checkpoints_in_one_run_do_not_count_the_same_time_twice()
        {
            var guard = NewGuard();
            guard.OnSyncSucceeded(_local);
            Advance(TimeSpan.FromDays(1));
            guard.Checkpoint();
            Advance(TimeSpan.FromDays(1));
            guard.Checkpoint();          // must not fold the whole run in again
            Advance(TimeSpan.FromHours(1));
            var d = guard.Evaluate();
            Assert.Equal(ClockStatus.Ok, d.Status);
            Assert.InRange(d.SinceSync.TotalHours, 48.9, 49.1);
        }

        [Fact]
        public void The_sync_window_and_the_hard_stop_come_from_the_server_catalog()
        {
            var policy = new ClockPolicy();
            var catalog = new CashierCatalog();
            catalog.Config["sync_every_days"] = "2";
            catalog.Config["offline_hard_stop_days"] = "4";
            policy.ApplyCatalog(catalog);
            Assert.Equal(2, policy.SyncEveryDays);
            Assert.Equal(4, policy.HardStopDays);

            var guard = new ServerClockGuard(_dir, _key, "dev-1", policy, () => _local, () => _mono);
            guard.OnSyncSucceeded(_local);
            Advance(TimeSpan.FromDays(2) + TimeSpan.FromHours(1));
            Assert.Equal(ClockStatus.SyncDue, guard.Evaluate().Status);
            Advance(TimeSpan.FromDays(2));
            Assert.Equal(ClockStatus.Blocked, guard.Evaluate().Status);
        }

        [Fact]
        public void A_nonsense_catalog_policy_is_ignored()
        {
            var policy = new ClockPolicy();
            var catalog = new CashierCatalog();
            catalog.Config["sync_every_days"] = "0";
            catalog.Config["offline_hard_stop_days"] = "3"; // not after a 3-day sync window
            policy.ApplyCatalog(catalog);
            Assert.Equal(3, policy.SyncEveryDays);
            Assert.Equal(5, policy.HardStopDays);

            policy.ApplyCatalog(null); // no catalog yet: defaults stay
            Assert.Equal(3, policy.SyncEveryDays);
            Assert.Equal(5, policy.HardStopDays);
        }

        [Fact]
        public void An_edited_state_file_forces_an_online_sync()
        {
            var guard = NewGuard();
            guard.OnSyncSucceeded(_local);
            File.WriteAllText(guard.StatePath, "{\"StateJson\":\"{}\",\"Seal\":\"deadbeef\"}");
            var reopened = NewGuard();
            var d = reopened.Evaluate();
            Assert.Equal(ClockStatus.NeverSynced, d.Status);
            Assert.False(d.AllowUse);
        }

        [Fact]
        public void A_sync_resets_the_window()
        {
            var guard = NewGuard();
            guard.OnSyncSucceeded(_local);
            Advance(TimeSpan.FromDays(4));
            Assert.Equal(ClockStatus.SyncDue, guard.Evaluate().Status);
            guard.OnSyncSucceeded(_local);
            var d = guard.Evaluate();
            Assert.Equal(ClockStatus.Ok, d.Status);
            Assert.True(d.AllowUse);
        }

        public void Dispose()
        {
            try { if (Directory.Exists(_dir)) Directory.Delete(_dir, true); } catch { }
        }
    }
}
