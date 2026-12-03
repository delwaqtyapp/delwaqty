using System;
using System.Net.Http;

namespace Delwaqty.Pos.Core.Staff
{
    /// <summary>
    /// The one place the staff sign-in pieces are put together, so the app host needs a single
    /// call: login client + first-password client share the project URL and anon key.
    /// </summary>
    public static class StaffSessionFactory
    {
        public static StaffSessionManager Create(string baseUrl, string anonKey, Func<StaffRoster> roster, HttpClient http = null)
        {
            return new StaffSessionManager(
                new CashierStaffLoginClient(baseUrl, anonKey, http),
                roster,
                new StaffPasswordClient(baseUrl, anonKey, http));
        }
    }
}
