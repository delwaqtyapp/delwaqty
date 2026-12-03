using System;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// Who is selling, as the receipt names them: a title by role, then the person.
    /// Owner decision (2026-12-03): the owner prints as مدير, a branch manager as
    /// مشرف, and everyone on the shop floor as أستاذ. There is no supervisor role in
    /// the staff taxonomy (branch_manager / cashier / kitchen), so مشرف maps to
    /// branch_manager and nothing invents a new role.
    /// </summary>
    public static class SellerLabel
    {
        public const string OwnerTitle = "مدير";
        public const string SupervisorTitle = "مشرف";
        public const string StaffTitle = "أستاذ";

        /// <summary>The title for a session. An owner session is known by its kind, not its role.</summary>
        public static string TitleFor(bool isOwner, string staffRole)
        {
            if (isOwner) return OwnerTitle;
            switch ((staffRole ?? "").Trim().ToLowerInvariant())
            {
                case "branch_manager": return SupervisorTitle;
                case "cashier":
                case "kitchen": return StaffTitle;
                default: return StaffTitle;   // unknown role prints as staff, never blank
            }
        }

        /// <summary>"مدير محمد". A missing name leaves the title alone, never a dangling space.</summary>
        public static string Compose(string title, string name)
        {
            var t = (title ?? "").Trim();
            var n = (name ?? "").Trim();
            if (t.Length == 0) return n;
            if (n.Length == 0) return t;
            return t + " " + n;
        }

        /// <summary>The receipt line, label included. Null when there is nobody to name.</summary>
        public static string Format(string title, string name)
        {
            var who = Compose(title, name);
            return who.Length == 0 ? null : "البائع: " + who;
        }
    }
}
