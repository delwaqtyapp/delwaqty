using System;
using System.Windows;

namespace Delwaqty.Pos.Core.Licensing
{
    /// <summary>
    /// What the lock screen needs to know when the admin paused an account,
    /// as opposed to the subscription simply running out. Everything here comes
    /// from the server's answer; the screen never invents a reason or a name.
    /// </summary>
    public sealed class LockPausedInfo
    {
        /// <summary>The admin's reason, as the owner sees it in his own app.</summary>
        public string Reason { get; set; }

        /// <summary>Who paused it, e.g. "إدارة كاشير دلوقتي".</summary>
        public string By { get; set; }

        /// <summary>When, already formatted for the shop ("3 ديسمبر 2026 · 3:20 م").</summary>
        public string At { get; set; }

        public LockPausedInfo() { }

        public LockPausedInfo(string reason, string by, string at)
        {
            Reason = reason;
            By = by;
            At = at;
        }
    }
}
