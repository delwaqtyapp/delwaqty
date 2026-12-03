using System;
using System.Diagnostics;
using System.IO;
using System.Text.Json;
using Delwaqty.Pos.Core.Licensing;

namespace Delwaqty.Pos.Core.Time
{
    /// <summary>Owner policy for the anti-crack clock (voice notes, Dec 2 2026).</summary>
    public sealed class ClockPolicy
    {
        /// <summary>How often the app should reach the server for time.</summary>
        public int SyncEveryDays = 3;

        /// <summary>Offline use stops completely after this many days without a sync.</summary>
        public int HardStopDays = 5;

        /// <summary>A local clock that went backwards by more than this is tampering.</summary>
        public int RollbackToleranceMinutes = 2;

        /// <summary>
        /// Take the numbers from the server catalog (624's cashier_public_config),
        /// so the policy really is the server's. A missing or nonsensical value
        /// keeps the current one: the hard stop must always be after the sync
        /// window, or the app would demand a sync it can never satisfy.
        /// </summary>
        public void Apply(int? syncEveryDays, int? hardStopDays)
        {
            if (syncEveryDays.HasValue && syncEveryDays.Value >= 1 && syncEveryDays.Value <= 30)
                SyncEveryDays = syncEveryDays.Value;
            if (hardStopDays.HasValue && hardStopDays.Value > SyncEveryDays && hardStopDays.Value <= 120)
                HardStopDays = hardStopDays.Value;
        }

        /// <summary>Apply the policy the server sent with the catalog.</summary>
        public void ApplyCatalog(CashierCatalog catalog)
        {
            if (catalog == null) return;
            Apply(catalog.ConfigIntOrNull("sync_every_days"),
                  catalog.ConfigIntOrNull("offline_hard_stop_days"));
        }
    }

    public enum ClockStatus
    {
        /// <summary>Inside the sync window; offline use allowed.</summary>
        Ok = 0,
        /// <summary>Sync is due (banner) but offline use is still allowed.</summary>
        SyncDue = 1,
        /// <summary>Hard stop reached: the app must sync online before it opens.</summary>
        Blocked = 2,
        /// <summary>The local clock went backwards: tamper, force an online sync.</summary>
        Tampered = 3,
        /// <summary>No trusted time on this install yet (first run or lost state).</summary>
        NeverSynced = 4,
    }

    public sealed class ClockDecision
    {
        public ClockStatus Status;
        public DateTimeOffset TrustedNowUtc;
        public TimeSpan SinceSync;
        public bool AllowUse;
        public bool RequireOnlineSync;
        /// <summary>Machine code for the UI/log: OK, SYNC_DUE, OFFLINE_LIMIT, CLOCK_ROLLBACK, NO_TRUSTED_TIME, STATE_INVALID.</summary>
        public string Reason;

        public bool IsOk { get { return Status == ClockStatus.Ok; } }
    }

    /// <summary>
    /// The cashier's only trustworthy clock (owner rule: never trust the
    /// Windows clock alone). Trusted time is the server time captured at the
    /// last successful sync plus the elapsed time measured SINCE that sync,
    /// where elapsed is the larger of (a) the monotonic stopwatch of this
    /// process and (b) the wall-clock delta since the last checkpoint.
    ///
    /// Why the max: a reboot resets the stopwatch, so the wall delta has to
    /// carry the offline period; a forward wall jump only ever burns the
    /// user's own offline window (it forces an earlier sync, never buys extra
    /// time), while a BACKWARD wall jump is refused outright as tampering.
    ///
    /// State lives in one file next to the license seal, HMAC-sealed with the
    /// per-install device key (LocalLicenseSeal), so an edited file is treated
    /// as no state at all and the app must sync online.
    /// </summary>
    public sealed class ServerClockGuard
    {
        private const string SealPrefix = "DELWQ-CLOCK-v1";

        private readonly string _path;
        private readonly byte[] _deviceKey;
        private readonly string _deviceId;
        private readonly ClockPolicy _policy;
        private readonly Func<DateTimeOffset> _localClock;
        private readonly Func<TimeSpan> _monotonic;
        /// <summary>
        /// Where the monotonic measure starts counting. It is rebased on every
        /// checkpoint and every successful sync: without that, the stopwatch
        /// reading keeps including time already folded into the stored state
        /// (or already replaced by the server's anchor), and each checkpoint
        /// adds the whole run again.
        /// </summary>
        private TimeSpan _monoBaseline;

        private ClockState _state;
        private bool _loaded;

        public ServerClockGuard(string rootDir, byte[] deviceKey, string deviceId,
            ClockPolicy policy = null,
            Func<DateTimeOffset> localClock = null,
            Func<TimeSpan> monotonic = null)
        {
            if (string.IsNullOrEmpty(rootDir)) throw new ArgumentNullException("rootDir");
            if (deviceKey == null || deviceKey.Length == 0) throw new ArgumentNullException("deviceKey");
            Directory.CreateDirectory(rootDir);
            _path = Path.Combine(rootDir, "clock.state");
            _deviceKey = deviceKey;
            _deviceId = deviceId ?? "";
            _policy = policy ?? new ClockPolicy();
            _localClock = localClock ?? (() => DateTimeOffset.UtcNow);
            _monotonic = monotonic ?? DefaultMonotonic;
            _monoBaseline = _monotonic();
        }

        private static readonly Stopwatch ProcessClock = Stopwatch.StartNew();
        private static TimeSpan DefaultMonotonic() { return ProcessClock.Elapsed; }

        public string StatePath { get { return _path; } }
        public ClockPolicy Policy { get { return _policy; } }

        /// <summary>
        /// Evaluate the clock for this run. Pure read: nothing is written, so
        /// calling it on the splash screen cannot itself extend anything.
        /// </summary>
        public ClockDecision Evaluate()
        {
            var state = Load();
            var localNow = _localClock();
            if (state == null)
            {
                return new ClockDecision
                {
                    Status = ClockStatus.NeverSynced,
                    TrustedNowUtc = localNow,
                    SinceSync = TimeSpan.Zero,
                    AllowUse = false,
                    RequireOnlineSync = true,
                    Reason = "NO_TRUSTED_TIME",
                };
            }
            var elapsed = ElapsedSinceCheckpoint(state, localNow, out var rolledBack);
            if (rolledBack)
            {
                return new ClockDecision
                {
                    Status = ClockStatus.Tampered,
                    TrustedNowUtc = state.AnchorServerUtc.AddSeconds(state.AccumulatedSeconds),
                    SinceSync = TimeSpan.FromSeconds(state.AccumulatedSeconds),
                    AllowUse = false,
                    RequireOnlineSync = true,
                    Reason = "CLOCK_ROLLBACK",
                };
            }
            var sinceSync = TimeSpan.FromSeconds(state.AccumulatedSeconds) + elapsed;
            var trusted = state.AnchorServerUtc + sinceSync;
            var decision = new ClockDecision
            {
                TrustedNowUtc = trusted,
                SinceSync = sinceSync,
                AllowUse = true,
                RequireOnlineSync = false,
                Reason = "OK",
            };
            if (sinceSync >= TimeSpan.FromDays(_policy.HardStopDays))
            {
                decision.Status = ClockStatus.Blocked;
                decision.AllowUse = false;
                decision.RequireOnlineSync = true;
                decision.Reason = "OFFLINE_LIMIT";
            }
            else if (sinceSync >= TimeSpan.FromDays(_policy.SyncEveryDays))
            {
                decision.Status = ClockStatus.SyncDue;
                decision.RequireOnlineSync = true; // banner, not a stop
                decision.Reason = "SYNC_DUE";
            }
            else
            {
                decision.Status = ClockStatus.Ok;
            }
            return decision;
        }

        /// <summary>
        /// Fold the elapsed time into the stored state. Call on every sale and
        /// on app close so a reboot cannot lose an offline stretch.
        /// </summary>
        public void Checkpoint()
        {
            var state = Load();
            if (state == null) return;
            var localNow = _localClock();
            var elapsed = ElapsedSinceCheckpoint(state, localNow, out var rolledBack);
            if (rolledBack) return; // never advance a tampered clock
            state.AccumulatedSeconds += elapsed.TotalSeconds;
            state.LastSeenLocalUtc = localNow;
            _monoBaseline = _monotonic(); // this stretch is in the state now
            Save(state);
        }

        /// <summary>Record a successful server sync: the server is the only time authority.</summary>
        public void OnSyncSucceeded(DateTimeOffset serverNowUtc)
        {
            var state = new ClockState
            {
                AnchorServerUtc = serverNowUtc,
                AccumulatedSeconds = 0,
                LastSeenLocalUtc = _localClock(),
            };
            _monoBaseline = _monotonic(); // the server's anchor replaces everything before it
            Save(state);
        }

        /// <summary>Forget the trusted time (sign-out, tamper recovery, reinstall).</summary>
        public void Reset()
        {
            _state = null;
            _loaded = true;
            _monoBaseline = _monotonic();
            try { if (File.Exists(_path)) File.Delete(_path); } catch { }
        }

        private TimeSpan ElapsedSinceCheckpoint(ClockState state, DateTimeOffset localNow, out bool rolledBack)
        {
            rolledBack = false;
            var wall = localNow - state.LastSeenLocalUtc;
            var tolerance = TimeSpan.FromMinutes(_policy.RollbackToleranceMinutes);
            if (wall < TimeSpan.Zero && wall.Duration() > tolerance)
            {
                rolledBack = true;
                return TimeSpan.Zero;
            }
            var session = _monotonic() - _monoBaseline;
            if (session < TimeSpan.Zero) session = TimeSpan.Zero;
            var elapsed = session > wall ? session : wall;
            return elapsed < TimeSpan.Zero ? TimeSpan.Zero : elapsed;
        }

        private ClockState Load()
        {
            if (_loaded) return _state;
            _loaded = true;
            _state = ReadState();
            return _state;
        }

        private ClockState ReadState()
        {
            try
            {
                if (!File.Exists(_path)) return null;
                var file = JsonSerializer.Deserialize<ClockFile>(File.ReadAllText(_path));
                if (file == null || file.StateJson == null || file.Seal == null) return null;
                if (!LocalLicenseSeal.VerifyState(SealPrefix + "|" + file.StateJson, _deviceId, file.Seal, _deviceKey))
                    return null; // edited or foreign install: no trusted time
                var state = JsonSerializer.Deserialize<ClockState>(file.StateJson);
                if (state == null || state.AccumulatedSeconds < 0) return null;
                return state;
            }
            catch
            {
                return null;
            }
        }

        private void Save(ClockState state)
        {
            var stateJson = JsonSerializer.Serialize(state);
            var file = new ClockFile
            {
                StateJson = stateJson,
                Seal = LocalLicenseSeal.SealState(SealPrefix + "|" + stateJson, _deviceId, _deviceKey),
            };
            File.WriteAllText(_path, JsonSerializer.Serialize(file));
            _state = state;
            _loaded = true;
        }

        private sealed class ClockFile
        {
            public string StateJson { get; set; }
            public string Seal { get; set; }
        }

        private sealed class ClockState
        {
            public DateTimeOffset AnchorServerUtc { get; set; }
            public double AccumulatedSeconds { get; set; }
            public DateTimeOffset LastSeenLocalUtc { get; set; }
        }
    }
}
