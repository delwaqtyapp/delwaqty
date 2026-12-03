using System;

namespace Delwaqty.Pos.Core.Licensing
{
    /// <summary>
    /// The words on the lock screen, in one place so the screen and its tests
    /// cannot drift. Approved mockup, Dec 3 2026 ("صح وكمل").
    /// </summary>
    public static class LockCopy
    {
        public const string Title = "البيع متوقف مؤقتاً";
        public const string Button = "مزامنة دلوقتي";

        public const string Sub =
            "لازم تتصل بالإنترنت عشان نتأكد من ساعة الجهاز ونرجّع البرنامج يشتغل.";

        /// <summary>Reassurance that nothing was lost: the till keeps its own books.</summary>
        public const string NothingLost = "مفيش أي بيانات ضاعت — الفواتير والوردية زي ما هي.";

        /// <summary>Days as the screen says them; 0 means the catalog never loaded.</summary>
        private static string Days(int hardStopDays)
        {
            if (hardStopDays <= 0) return "فترة";
            if (hardStopDays == 1) return "يوم واحد";
            if (hardStopDays == 2) return "يومين";
            return hardStopDays <= 10 ? hardStopDays + " أيام" : hardStopDays + " يوم";
        }

        private static bool IsOffline(string clockReason)
        {
            return clockReason == "OFFLINE_LIMIT";
        }

        /// <summary>The primary reason line for a clock decision.</summary>
        public static string Reason(string clockReason)
        {
            return Reason(clockReason, 0);
        }

        /// <summary>
        /// The primary reason line, with the real offline limit when that is the
        /// reason (#1386): the reason says how long, the "أو:" line says the
        /// OTHER way in, so the card never says the same thing twice.
        /// </summary>
        public static string Reason(string clockReason, int hardStopDays)
        {
            switch (clockReason)
            {
                case "CLOCK_ROLLBACK":
                    return "تم اكتشاف تغيير في ساعة الجهاز (اترجعت لورا).";
                case "OFFLINE_LIMIT":
                    return "البرنامج بقاله " + Days(hardStopDays) + " من غير اتصال بالسيرفر.";
                case "NO_TRUSTED_TIME":
                    return "البرنامج لسه ما اتأكدش من ساعة الجهاز من السيرفر.";
                default:
                    return "البرنامج محتاج يتأكد من ساعة الجهاز من السيرفر.";
            }
        }

        /// <summary>
        /// A licence that stopped with no date to count down: suspended, revoked,
        /// or an answer this build cannot read. The till is locked, so the strip
        /// has to say why rather than leaving a blocked sale unexplained (#1393).
        /// </summary>
        public static string Stopped(string licenceStatus)
        {
            switch ((licenceStatus ?? "").Trim().ToLowerInvariant())
            {
                // The most common mid-session lock: the subscription simply ran
                // out. It must read as the subscription ending, never as "we are
                // not sure" - the shop knows exactly what happened (#1395).
                case "expired":
                    return "الاشتراك خلص — البيع متوقف لحد التجديد";
                case "none":
                    return "مفيش اشتراك مفعّل على الحساب — البيع متوقف";
                case "suspended":
                    return "الاشتراك موقوف — البيع متوقف لحد ما يتراجع من الدعم";
                case "revoked":
                    return "الترخيص ملغي — البيع متوقف";
                default:
                    return "مش متأكدين من حالة الترخيص — البيع متوقف لحد ما نتأكد من السيرفر";
            }
        }

        /// <summary>
        /// What the button under a stopped-licence line does. A lapsed or missing
        /// subscription is renewed; a suspension or an unreadable answer is
        /// something to open and look at.
        /// </summary>
        public static string StoppedAction(string licenceStatus)
        {
            var status = (licenceStatus ?? "").Trim().ToLowerInvariant();
            return status == "expired" || status == "none" ? "جدّد من هنا" : "افتح الاشتراك";
        }

        /// <summary>The one-line strip above the card.</summary>
        public static string Strip(string clockReason)
        {
            return Strip(clockReason, 0);
        }

        public static string Strip(string clockReason, int hardStopDays)
        {
            switch (clockReason)
            {
                case "CLOCK_ROLLBACK":
                    return "تم تغيير ساعة الجهاز — البيع متوقف لحد المزامنة";
                case "OFFLINE_LIMIT":
                    return "البرنامج بقاله " + Days(hardStopDays) + " من غير اتصال — البيع متوقف لحد المزامنة";
                default:
                    return "محتاجين نتأكد من ساعة الجهاز — البيع متوقف لحد المزامنة";
            }
        }

        /// <summary>
        /// The second way to land here: the offline hard stop. The number of
        /// days is server config (offline_hard_stop_days), never a constant in
        /// the copy (#1382); 0 or less means the catalog never loaded, so the
        /// line says "a while" instead of inventing a number.
        /// </summary>
        public static string AlsoOffline(int hardStopDays)
        {
            return "أو: البرنامج بقاله " + Days(hardStopDays) + " من غير اتصال بالسيرفر — نفس الشاشة ونفس الزرار.";
        }

        /// <summary>
        /// The OTHER way a shop lands here, so the card never repeats the reason
        /// it already gave (#1386): an offline stop explains the clock route,
        /// anything else explains the offline route.
        /// </summary>
        public static string OtherWay(string clockReason, int hardStopDays)
        {
            if (IsOffline(clockReason))
                return "أو: ساعة الجهاز اتغيّرت أو رجعت لورا — نفس الشاشة ونفس الزرار.";
            return AlsoOffline(hardStopDays);
        }

        public static string LastSync(TimeSpan? since)
        {
            if (!since.HasValue) return "مفيش اتصال ناجح بالسيرفر لسه.";
            var days = (int)since.Value.TotalDays;
            if (days >= 1) return "آخر اتصال ناجح بالسيرفر: من " + days + " يوم.";
            var hours = (int)since.Value.TotalHours;
            if (hours >= 1) return "آخر اتصال ناجح بالسيرفر: من " + hours + " ساعة.";
            return "آخر اتصال ناجح بالسيرفر: من دقايق.";
        }

        public static string Help(string supportPhone)
        {
            return string.IsNullOrEmpty(supportPhone)
                ? "لو الاتصال مش راضي ينجح، اتصل بالدعم."
                : "لو الاتصال مش راضي ينجح، اتصل بالدعم: " + supportPhone;
        }

        public const string StillBlocked = "لسه محتاجين اتصال بالسيرفر. جرّب تاني بعد ما تتأكد من الإنترنت.";

        // ---- The paused-by-admin state (approved mockup, Dec 3 2026) ----------
        // Same card as the stopped till, but nothing on it suggests the cashier
        // can fix it: an admin paused the account, an admin turns it back on.

        public const string PausedTitle = "البيع متوقف من المسؤول";

        public const string PausedSub =
            "الحساب موقوف من الإدارة مؤقتاً · البيانات في أمان · مش محتاج تعمل أي حاجة";

        /// <summary>Who paused it and when, as the server reported it.</summary>
        public static string PausedWho(string by, string at)
        {
            var who = string.IsNullOrWhiteSpace(by) ? "إدارة كاشير دلوقتي" : by.Trim();
            return string.IsNullOrWhiteSpace(at)
                ? "إيقاف بواسطة " + who
                : "إيقاف بواسطة " + who + " · " + at.Trim();
        }

        public const string PausedPrimary = "كلم الدعم";

        public const string PausedNote =
            "لما الإدارة ترجع تشغّل الحساب، البرنامج بيفتح لوحده من غير ما تعمل أي حاجة. " +
            "الفواتير اللي اتسجلت قبل الوقف محفوظة ومش هتتأثر.";

        public const string StillPaused =
            "الحساب لسه موقوف. المزامنة مش هترجّعه — كلم الدعم أو استنى الإدارة.";

        /// <summary>The shorter label for the sync button on the paused card.</summary>
        public const string SyncShort = "مزامنة البيانات";

        /// <summary>The primary button when the subscription itself ended.</summary>
        public const string Renew = "جدّد من هنا";

        /// <summary>The reassurance under the stopped-till card.</summary>
        public const string NothingKept =
            "لما تجدد، كل حاجة ترجع زي ما هي: الأصناف، الوردية، والفواتير اللي اتسجلت قبل التوقف.";
    }
}
