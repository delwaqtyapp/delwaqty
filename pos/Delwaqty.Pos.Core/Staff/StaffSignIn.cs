using System;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Auth;

namespace Delwaqty.Pos.Core.Staff
{
    public enum StaffLoginOutcome
    {
        Ok = 0,
        /// <summary>Unknown person or wrong password: the server never says which.</summary>
        InvalidCredentials = 1,
        TooManyAttempts = 2,
        Unavailable = 3,
        /// <summary>The login function is not deployed on this project yet.</summary>
        NotDeployed = 4,
        BadResponse = 5,
        Network = 6,
    }

    public sealed class StaffLoginResult
    {
        public StaffLoginOutcome Outcome;
        public AuthSession Session;
        /// <summary>The merchant_staff row the server signed in (cashier-staff-login), when it says.</summary>
        public string StaffId;
        /// <summary>The password was right but it is the one-time password: only a password change is allowed.</summary>
        public bool MustChangePassword;
        public string Error;
        public bool Ok { get { return Outcome == StaffLoginOutcome.Ok && Session != null; } }
    }

    /// <summary>
    /// How a staff username + password becomes a session. An interface because the
    /// sign-in method is still an owner decision; the screen and the session logic
    /// do not care which method sits behind it.
    /// </summary>
    public interface IStaffAuth
    {
        Task<StaffLoginResult> SignInAsync(string merchantId, string username, string password);
    }

    /// <summary>
    /// Contract for the cashier-staff-login edge function (its own PR):
    ///   POST /functions/v1/cashier-staff-login
    ///   { "merchant_id": uuid, "username": text, "password": text }
    ///   200 { access_token, refresh_token, expires_in }  (tokens only)
    ///   401 invalid_credentials (unknown user AND wrong password, identical)
    ///   429 too_many_attempts (per shop + username)
    ///   404 function not deployed
    /// Same answer shape as auth-login-identifier, so tokens parse the same way.
    /// </summary>
    public sealed class CashierStaffLoginClient : IStaffAuth
    {
        private readonly HttpClient _http;
        private readonly string _baseUrl;
        private readonly string _anonKey;

        public CashierStaffLoginClient(string baseUrl, string anonKey, HttpClient http = null)
        {
            _baseUrl = (baseUrl ?? "").TrimEnd('/');
            _anonKey = anonKey;
            _http = http ?? new HttpClient();
        }

        public async Task<StaffLoginResult> SignInAsync(string merchantId, string username, string password)
        {
            var body = JsonSerializer.Serialize(new System.Collections.Generic.Dictionary<string, object>
            {
                ["merchant_id"] = merchantId,
                ["username"] = (username ?? "").Trim().ToLowerInvariant(),
                ["password"] = password ?? "",
            });
            HttpStatusCode status;
            string text;
            try
            {
                using (var req = new HttpRequestMessage(HttpMethod.Post, _baseUrl + "/functions/v1/cashier-staff-login"))
                {
                    req.Headers.Add("apikey", _anonKey);
                    req.Headers.Add("Authorization", "Bearer " + _anonKey);
                    req.Content = new StringContent(body, Encoding.UTF8, "application/json");
                    using (var res = await _http.SendAsync(req).ConfigureAwait(false))
                    {
                        status = res.StatusCode;
                        text = await res.Content.ReadAsStringAsync().ConfigureAwait(false);
                    }
                }
            }
            catch (Exception ex)
            {
                return new StaffLoginResult { Outcome = StaffLoginOutcome.Network, Error = ex.Message };
            }

            if (status == HttpStatusCode.OK)
            {
                var session = ParseTokens(text);
                return session == null
                    ? new StaffLoginResult { Outcome = StaffLoginOutcome.BadResponse, Error = "no tokens" }
                    : new StaffLoginResult { Outcome = StaffLoginOutcome.Ok, Session = session, StaffId = ParseStaffId(text), MustChangePassword = ParseMustChange(text) };
            }
            if (status == HttpStatusCode.Unauthorized)
                return new StaffLoginResult { Outcome = StaffLoginOutcome.InvalidCredentials };
            if ((int)status == 429)
                return new StaffLoginResult { Outcome = StaffLoginOutcome.TooManyAttempts };
            if (status == HttpStatusCode.NotFound)
                return new StaffLoginResult { Outcome = StaffLoginOutcome.NotDeployed, Error = "cashier-staff-login not deployed" };
            return new StaffLoginResult { Outcome = StaffLoginOutcome.Unavailable, Error = ((int)status).ToString() };
        }

        internal static bool ParseMustChange(string text)
        {
            try
            {
                using (var doc = JsonDocument.Parse(text))
                {
                    JsonElement v;
                    return doc.RootElement.TryGetProperty("must_change_password", out v) && v.ValueKind == JsonValueKind.True;
                }
            }
            catch (JsonException) { return false; }
        }

        internal static string ParseStaffId(string text)
        {
            try
            {
                using (var doc = JsonDocument.Parse(text))
                {
                    JsonElement v;
                    return doc.RootElement.TryGetProperty("staff_id", out v) && v.ValueKind == JsonValueKind.String
                        ? v.GetString() : null;
                }
            }
            catch (JsonException) { return null; }
        }

        internal static AuthSession ParseTokens(string text)
        {
            try
            {
                using (var doc = JsonDocument.Parse(text))
                {
                    var root = doc.RootElement;
                    JsonElement a, r, ex;
                    if (!root.TryGetProperty("access_token", out a) || a.ValueKind != JsonValueKind.String) return null;
                    if (!root.TryGetProperty("refresh_token", out r) || r.ValueKind != JsonValueKind.String) return null;
                    var secs = root.TryGetProperty("expires_in", out ex) && ex.ValueKind == JsonValueKind.Number
                        ? ex.GetInt32() : 3600;
                    return new AuthSession
                    {
                        AccessToken = a.GetString(),
                        RefreshToken = r.GetString(),
                        ExpiresAtUtc = DateTimeOffset.UtcNow.AddSeconds(secs),
                    };
                }
            }
            catch (JsonException) { return null; }
        }
    }

    /// <summary>
    /// Who is at the till. Pure state, no UI. The owner session stays the device's
    /// base identity; a staff session is only held while that person is signed in,
    /// and is never persisted (a restart returns to the staff picker, so a
    /// walked-away till cannot be resumed by the next person).
    /// </summary>
    public sealed class StaffSessionManager
    {
        private readonly IStaffAuth _auth;
        private readonly Func<StaffRoster> _roster;

        private readonly IStaffPasswordApi _passwords;

        // A one-time-password session waits here. It is NOT a signed-in staff session: nothing
        // reads Current/Session until the password change is done and a fresh sign-in succeeded.
        private StaffMember _pending;
        private AuthSession _pendingSession;
        private string _passwordSetTo;

        public StaffSessionManager(IStaffAuth auth, Func<StaffRoster> roster, IStaffPasswordApi passwords = null)
        {
            _auth = auth;
            _roster = roster;
            _passwords = passwords;
        }

        /// <summary>True while the picked person must set a new password before anything else.</summary>
        public bool NeedsNewPassword { get { return _pending != null && _pendingSession != null; } }
        public StaffMember PendingMember { get { return _pending; } }

        public StaffMember Current { get; private set; }
        public AuthSession Session { get; private set; }

        public bool IsStaffSignedIn { get { return Current != null && Session != null; } }

        /// <summary>Staff identity id to attach to shift and sale ops, or null for the owner.</summary>
        public string ActingStaffId { get { return Current == null ? null : Current.Id; } }

        /// <summary>
        /// Who is signed in with no network. There is no server token here and there is no
        /// pretending otherwise: <see cref="Session"/> stays null, and IsStaffSignedIn keeps
        /// meaning exactly what it meant - a staff member with a server session. Anything that
        /// needs to know "is a person at the till" asks IsStaffSignedIn OR IsOfflineStaffSignedIn,
        /// so no existing reader of Session changes meaning.
        /// </summary>
        public OfflineStaffSession OfflineSession { get; private set; }

        public bool IsOfflineStaffSignedIn { get { return OfflineSession != null && Current != null; } }

        /// <summary>
        /// Take the identity of a person who proved themselves against the sealed verifier on
        /// this PC. The caller has already verified the password; nothing here re-checks it.
        /// </summary>
        public void BeginOfflineSession(OfflineStaffSession session)
        {
            if (session == null || session.Member == null) return;
            ClearPending();
            Current = session.Member;
            Session = null;          // deliberately: offline has no token to hold
            OfflineSession = session;
        }

        public async Task<StaffLoginResult> SignInAsync(string merchantId, StaffMember member, string password)
        {
            if (member == null || !member.CanSignIn)
                return new StaffLoginResult { Outcome = StaffLoginOutcome.InvalidCredentials };
            // The person must still be on the roster the till knows.
            var known = _roster() == null ? null : _roster().FindById(member.Id);
            if (known == null || !known.CanSignIn)
                return new StaffLoginResult { Outcome = StaffLoginOutcome.InvalidCredentials };
            var res = await _auth.SignInAsync(merchantId, known.Username, password).ConfigureAwait(false);
            if (res.Ok)
            {
                // The login token must belong to the person picked. A server that names a
                // different staff row is refused; one that names none (older build) is
                // accepted, because server-side attribution stays correct either way.
                if (!string.IsNullOrEmpty(res.StaffId) &&
                    !string.Equals(res.StaffId, known.Id, StringComparison.OrdinalIgnoreCase))
                    return new StaffLoginResult { Outcome = StaffLoginOutcome.InvalidCredentials };
                if (res.MustChangePassword)
                {
                    // Right password, but the one-time one. Without the password client the
                    // first-password step can never finish, so refuse instead of holding a
                    // pending session the till cannot complete (review #1547).
                    if (_passwords == null)
                    {
                        ClearPending();
                        return new StaffLoginResult { Outcome = StaffLoginOutcome.Unavailable };
                    }
                    // Hold the session aside.
                    ClearPending();
                    _pending = known;
                    _pendingSession = res.Session;
                    return res;
                }
                ClearPending();
                Current = known;
                Session = res.Session;
            }
            return res;
        }

        /// <summary>
        /// Finish the first-password step: set the new password with the held session, clear
        /// the server barrier, then sign in again with the new password for a fresh session.
        /// Safe to retry: if the password is already set but the barrier call or the final
        /// sign-in failed, a retry with the same password skips the password write.
        /// </summary>
        public async Task<StaffPasswordResult> CompleteFirstPasswordAsync(string merchantId, string newPassword)
        {
            if (!NeedsNewPassword || _passwords == null)
                return new StaffPasswordResult { Outcome = StaffPasswordOutcome.Other };
            var alreadySet = _passwordSetTo != null && string.Equals(_passwordSetTo, newPassword, StringComparison.Ordinal);
            var res = await _passwords.ChangeAsync(_pendingSession, alreadySet ? null : newPassword).ConfigureAwait(false);
            if (res.PasswordWritten) _passwordSetTo = newPassword;
            if (res.Outcome != StaffPasswordOutcome.Ok)
            {
                if (res.Outcome == StaffPasswordOutcome.SessionExpired) ClearPending();
                return res;
            }
            var login = await _auth.SignInAsync(merchantId, _pending.Username, newPassword).ConfigureAwait(false);
            if (!login.Ok || login.MustChangePassword ||
                (!string.IsNullOrEmpty(login.StaffId) &&
                 !string.Equals(login.StaffId, _pending.Id, StringComparison.OrdinalIgnoreCase)))
                return new StaffPasswordResult { Outcome = StaffPasswordOutcome.SignInAfterFailed, PasswordWritten = true };
            Current = _pending;
            Session = login.Session;
            ClearPending();
            return new StaffPasswordResult { Outcome = StaffPasswordOutcome.Ok, PasswordWritten = true };
        }

        private void ClearPending()
        {
            _pending = null;
            _pendingSession = null;
            _passwordSetTo = null;
        }

        /// <summary>Back to the owner identity (switch staff, lock, end of shift).</summary>
        public void SignOut()
        {
            Current = null;
            Session = null;
            OfflineSession = null;
            ClearPending();
        }
    }
}
