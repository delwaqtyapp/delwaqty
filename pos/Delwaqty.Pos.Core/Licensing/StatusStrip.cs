using System;

namespace Delwaqty.Pos.Core.Licensing
{
    /// <summary>Which line the strip is showing. Order is the priority order.</summary>
    public enum StripKind
    {
        None = 0,
        ClockStopped = 1,
        /// <summary>Licence stopped with no date to count down: suspended, revoked, unreadable.</summary>
        LicenceStopped = 2,
        SyncOverdue = 3,
        Renewal = 4,
        OfflineFine = 5,
    }

    /// <summary>One strip line: what it says, what the button does, what sits beside it.</summary>
    public sealed class StripState
    {
        public StripKind Kind;
        public string Icon;
        public string Text;
        public string Action;
        public string Meta;

        public bool IsVisible { get { return Kind != StripKind.None; } }
    }

    /// <summary>
    /// The 42px strip under the top bar (approved mockup, Dec 3 2026): it only
    /// exists when there is something to say, and it says ONE thing. The four
    /// states and their priority are the design's - a stopped clock outranks a
    /// late sync, which outranks a subscription running out, which outranks the
    /// reassurance that an offline till is fine.
    ///
    /// Pure on purpose: the window hands it numbers, the strip decides nothing
    /// about the licence itself and never prints a price (the price lives on the
    /// subscription screen the renewal button opens).
    /// </summary>
    public static class StatusStrip
    {
        public const string Gold = "#D9A441";
        public const string Orange = "#E89B38";
        public const string Blue = "#5797D5";
        public const string Red = "#D94B55";

        /// <summary>
        /// One ink for all four colours: #120A20 measures 8.9 / 8.7 / 6.5 / 4.8
        /// on gold / orange / blue / red, so every state clears AA including the
        /// red one (#1391).
        /// </summary>
        public const string Ink = "#120A20";

        public static string Colour(StripKind kind)
        {
            switch (kind)
            {
                case StripKind.ClockStopped: return Red;
                case StripKind.LicenceStopped: return Red;
                case StripKind.SyncOverdue: return Orange;
                case StripKind.Renewal: return Gold;
                case StripKind.OfflineFine: return Blue;
                default: return null;
            }
        }

        /// <summary>Every state carries the same dark ink (see <see cref="Ink"/>).</summary>
        public static bool DarkText(StripKind kind)
        {
            return kind != StripKind.None;
        }

        /// <param name="clockBlocked">The clock decision forbids selling right now.</param>
        /// <param name="clockReason">CLOCK_ROLLBACK / OFFLINE_LIMIT / NO_TRUSTED_TIME ...</param>
        /// <param name="sinceSync">Time since the last successful server contact; null = never.</param>
        /// <param name="daysLeft">Days left on the subscription; null = lifetime, owner, or no date.</param>
        public static StripState Decide(bool clockBlocked, string clockReason,
            bool licenceLocked, string licenceStatus,
            TimeSpan? sinceSync, int? daysLeft, int renewBannerDays, int syncEveryDays, int hardStopDays)
        {
            if (clockBlocked)
            {
                return new StripState
                {
                    Kind = StripKind.ClockStopped,
                    Icon = "🔒",
                    // The lock screen's own line, not a second wording of it
                    // (#1394): NO_TRUSTED_TIME must not claim "بقاله 5 أيام".
                    Text = LockCopy.Strip(clockReason, hardStopDays),
                    Action = "مزامنة دلوقتي",
                    Meta = LastSync(sinceSync),
                };
            }

            if (licenceLocked)
            {
                return new StripState
                {
                    Kind = StripKind.LicenceStopped,
                    Icon = "⛔",
                    Text = LockCopy.Stopped(licenceStatus),
                    Action = LockCopy.StoppedAction(licenceStatus),
                    Meta = null,
                };
            }

            var overdue = !sinceSync.HasValue || sinceSync.Value.TotalDays >= Math.Max(1, syncEveryDays);
            if (overdue)
            {
                return new StripState
                {
                    Kind = StripKind.SyncOverdue,
                    Icon = "⚠️",
                    Text = "لازم توصل البرنامج بالإنترنت لتحديث الساعة",
                    Action = "اتصال دلوقتي",
                    Meta = LastSync(sinceSync),
                };
            }

            if (daysLeft.HasValue && daysLeft.Value <= Math.Max(0, renewBannerDays))
            {
                return new StripState
                {
                    Kind = StripKind.Renewal,
                    Icon = "👑",
                    Text = daysLeft.Value <= 0
                        ? "اشتراكك خلص — جدّد عشان البيع يكمل"
                        : "اشتراكك قرب يخلص — " + Remaining(daysLeft.Value),
                    Action = "جدّد من هنا",
                    Meta = null,
                };
            }

            if (sinceSync.HasValue && sinceSync.Value.TotalDays >= 1)
            {
                return new StripState
                {
                    Kind = StripKind.OfflineFine,
                    Icon = "☁️",
                    Text = "مفيش اتصال بالسيرفر — البرنامج شغال عادي",
                    Action = null,
                    Meta = null,
                };
            }

            return new StripState { Kind = StripKind.None };
        }

        /// <summary>
        /// Whole days left, rounded UP like the server's days_left and
        /// AccountStatusMap.ApplyActivation: a subscription with three hours on
        /// it has one day left, not zero, so the strip cannot claim it already
        /// ended (#1395). Null when there is no date (lifetime, owner).
        /// </summary>
        public static int? DaysLeft(DateTimeOffset? expiresAt, DateTimeOffset nowUtc)
        {
            if (!expiresAt.HasValue) return null;
            return (int)Math.Ceiling((expiresAt.Value - nowUtc).TotalDays);
        }

        /// <summary>
        /// The top-bar badge: the plan word and the days left on it. It asks
        /// DaysLeft for the number rather than counting for itself, so the badge
        /// and the strip cannot disagree about the same licence (#1395 fixed the
        /// strip; the badge kept truncating, so a licence with three hours on it
        /// read "0 يوم" up top while the strip said one day left).
        ///
        /// Grace is "the date has passed", not "the rounded number is negative":
        /// ceil(-3 hours) is 0, so a negative test would print "0 يوم" for a
        /// licence that has just run out.
        /// </summary>
        public static string LicenceBadge(bool locked, string status, string plan,
            DateTimeOffset? expiresAt, DateTimeOffset nowUtc)
        {
            if (locked)
            {
                return status == "suspended" ? "موقوف ⛔" : "منتهي ⛔";
            }
            var text = plan == "trial" ? "تجريبي" : "مفعل";
            var daysLeft = DaysLeft(expiresAt, nowUtc);
            if (!daysLeft.HasValue) return text;
            if (!expiresAt.HasValue || expiresAt.Value <= nowUtc) return text + " (منتهي - فترة سماح)";
            return text + " (" + daysLeft.Value + " يوم)";
        }

        /// <summary>
        /// The line beside the button, in the mockup's own wording
        /// ("آخر اتصال بالسيرفر: 4 أيام") rather than the lock screen's sentence.
        /// </summary>
        private static string LastSync(TimeSpan? since)
        {
            if (!since.HasValue) return "لسه ما اتصلش بالسيرفر";
            var days = (int)since.Value.TotalDays;
            if (days >= 1) return "آخر اتصال بالسيرفر: " + Days(days);
            var hours = (int)since.Value.TotalHours;
            if (hours >= 1) return "آخر اتصال بالسيرفر: من " + hours + " ساعة";
            return "آخر اتصال بالسيرفر: من دقايق";
        }

        /// <summary>"باقي 5 أيام" with the Arabic plural the rest of the app uses.</summary>
        private static string Remaining(int days)
        {
            if (days == 1) return "باقي يوم واحد";
            if (days == 2) return "باقي يومين";
            return days <= 10 ? "باقي " + days + " أيام" : "باقي " + days + " يوم";
        }

        /// <summary>Same wording as the lock screen's reason line: "N أيام" / "N يوم".</summary>
        private static string Days(int hardStopDays)
        {
            if (hardStopDays <= 0) return "فترة";
            if (hardStopDays == 1) return "يوم واحد";
            if (hardStopDays == 2) return "يومين";
            return hardStopDays <= 10 ? hardStopDays + " أيام" : hardStopDays + " يوم";
        }
    }
}
