using System;
using System.Collections.Generic;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Threading.Tasks;

namespace Delwaqty.Pos.Core.Auth
{
    public enum LoginOutcome
    {
        Ok = 0,
        /// <summary>Unknown identifier or wrong password - the server does not say which.</summary>
        InvalidCredentials = 1,
        /// <summary>Too many attempts: wait, then try again.</summary>
        TooManyAttempts = 2,
        /// <summary>Server side trouble (503): try again later.</summary>
        Unavailable = 3,
        /// <summary>The login function is not deployed on this project.</summary>
        NotDeployed = 4,
        BadResponse = 5,
        Network = 6,
    }

    public sealed class LoginResult
    {
        public LoginOutcome Outcome;
        public AuthSession Session;
        public string Error;

        public bool Ok { get { return Outcome == LoginOutcome.Ok && Session != null; } }
    }

    public sealed class SignUpResult
    {
        public bool Ok;
        /// <summary>EMAIL_TAKEN | WEAK_PASSWORD | INVALID_EMAIL | CONFIRM_EMAIL | NETWORK | BAD_RESPONSE | ...</summary>
        public string Reason;
        public AuthSession Session;
        public string Error;
        /// <summary>True when the project asks for e-mail confirmation, so there is no session yet.</summary>
        public bool NeedsEmailConfirm;
        /// <summary>
        /// True when the username the buyer typed is now on the account. False
        /// while Ok is true means the account exists but the login username
        /// does not: the screen must say why and let them pick another, or the
        /// buyer would believe they can sign in with a name that is not theirs.
        /// </summary>
        public bool UsernameClaimed;
        /// <summary>USERNAME_TAKEN | INVALID_USERNAME | TOO_MANY_CHANGES | EMAIL_CONFIRM_REQUIRED | NETWORK</summary>
        public string UsernameReason;
    }

    public sealed class UsernameResult
    {
        public bool Ok;
        /// <summary>INVALID_USERNAME | USERNAME_TAKEN | TOO_MANY_CHANGES | NOT_SIGNED_IN | NETWORK</summary>
        public string Reason;
        public string Username;
        public bool Unchanged;
        public string Error;
    }

    /// <summary>
    /// Cashier accounts: sign-up, sign-in and the username claim, on top of the
    /// platform's existing auth (migration 624 plus the auth-login-identifier
    /// edge function).
    ///
    /// Sign-in goes THROUGH the edge function, never through a client-side
    /// email lookup: the client posts (identifier, password) and receives
    /// session tokens only - no user object, no e-mail. That function accepts
    /// the sign-up e-mail, a verified phone or the username, and answers an
    /// unknown identifier and a wrong password with the same 401.
    /// </summary>
    public sealed class AccountService
    {
        private readonly HttpClient _http;
        private readonly string _baseUrl;
        private readonly string _anonKey;

        public AccountService(string baseUrl, string anonKey, HttpClient http = null)
        {
            _baseUrl = (baseUrl ?? "").TrimEnd('/');
            _anonKey = anonKey;
            _http = http ?? new HttpClient();
        }

        /// <summary>Sign in with the e-mail, the verified phone or the username.</summary>
        public async Task<LoginResult> SignInAsync(string identifier, string password)
        {
            var body = "{\"identifier\":" + JsonString(identifier) +
                       ",\"password\":" + JsonString(password) + "}";
            HttpStatusCode status;
            string text;
            try
            {
                using (var req = new HttpRequestMessage(HttpMethod.Post, _baseUrl + "/functions/v1/auth-login-identifier"))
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
                return new LoginResult { Outcome = LoginOutcome.Network, Error = ex.Message };
            }

            if (status == HttpStatusCode.OK)
            {
                var session = ParseTokens(text, out var parseError);
                if (session == null)
                    return new LoginResult { Outcome = LoginOutcome.BadResponse, Error = parseError };
                return new LoginResult { Outcome = LoginOutcome.Ok, Session = session };
            }
            if (status == HttpStatusCode.Unauthorized)
                return new LoginResult { Outcome = LoginOutcome.InvalidCredentials, Error = ErrorCode(text) };
            if ((int)status == 429)
                return new LoginResult { Outcome = LoginOutcome.TooManyAttempts, Error = ErrorCode(text) };
            if (status == HttpStatusCode.NotFound)
                return new LoginResult { Outcome = LoginOutcome.NotDeployed, Error = "auth-login-identifier not deployed" };
            return new LoginResult { Outcome = LoginOutcome.Unavailable, Error = (int)status + " " + ErrorCode(text) };
        }

        /// <summary>
        /// Create the platform account from the cashier. The auth trigger makes
        /// the customer profile (full name + phone from the sign-up metadata);
        /// the username is claimed separately because nothing sets it today.
        /// </summary>
        public Task<SignUpResult> SignUpAsync(string email, string password, string fullName, string phone)
        {
            return SignUpAsync(email, password, fullName, phone, null);
        }

        /// <summary>
        /// Create the account and, when a username was typed, claim it. The
        /// account is made first because username is the platform's login
        /// identifier and the claim needs the buyer's own session (625); the
        /// claim's answer is carried back instead of being dropped, so a taken
        /// username can never look like a finished sign-up.
        /// </summary>
        public async Task<SignUpResult> SignUpAsync(string email, string password, string fullName, string phone,
            string username)
        {
            var res = await CreateAccountAsync(email, password, fullName, phone).ConfigureAwait(false);
            if (!res.Ok || string.IsNullOrEmpty(username)) return res;
            if (res.Session == null)
            {
                // No session yet: the username has to wait for the confirmation
                // link, so say so rather than claiming it silently failed.
                res.UsernameReason = "EMAIL_CONFIRM_REQUIRED";
                return res;
            }
            var claim = await SetUsernameAsync(res.Session, username).ConfigureAwait(false);
            res.UsernameClaimed = claim.Ok;
            if (!claim.Ok) res.UsernameReason = claim.Reason ?? "USERNAME_FAILED";
            return res;
        }

        private async Task<SignUpResult> CreateAccountAsync(string email, string password, string fullName, string phone)
        {
            var body = "{\"email\":" + JsonString(email) +
                       ",\"password\":" + JsonString(password) +
                       ",\"data\":{\"full_name\":" + JsonString(fullName) +
                       ",\"phone\":" + JsonString(phone) +
                       ",\"language\":\"ar\"}}";
            HttpStatusCode status;
            string text;
            try
            {
                using (var req = new HttpRequestMessage(HttpMethod.Post, _baseUrl + "/auth/v1/signup"))
                {
                    req.Headers.Add("apikey", _anonKey);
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
                return new SignUpResult { Ok = false, Reason = "NETWORK", Error = ex.Message };
            }
            if (status != HttpStatusCode.OK && (int)status != 201)
                return new SignUpResult { Ok = false, Reason = SignUpReason(status, text), Error = text };

            var session = ParseTokens(text, out var parseError);
            if (session == null)
            {
                // No tokens: the project wants the e-mail confirmed first.
                if (text != null && text.IndexOf("\"id\"", StringComparison.Ordinal) >= 0)
                    return new SignUpResult { Ok = true, NeedsEmailConfirm = true };
                return new SignUpResult { Ok = false, Reason = "BAD_RESPONSE", Error = parseError };
            }
            return new SignUpResult { Ok = true, Session = session };
        }

        /// <summary>
        /// Claim or change the login username through cashier_set_username
        /// (migration 625), which owns the format rules, the case-insensitive
        /// uniqueness check and the 3-changes-per-day cap server-side.
        /// </summary>
        public async Task<UsernameResult> SetUsernameAsync(AuthSession session, string username)
        {
            if (session == null || string.IsNullOrEmpty(session.AccessToken))
                return new UsernameResult { Ok = false, Reason = "NOT_SIGNED_IN" };
            try
            {
                using (var req = new HttpRequestMessage(HttpMethod.Post,
                    _baseUrl + "/rest/v1/rpc/cashier_set_username"))
                {
                    req.Headers.Add("apikey", _anonKey);
                    req.Headers.Add("Authorization", "Bearer " + session.AccessToken);
                    req.Content = new StringContent("{\"p_username\":" + JsonString(username) + "}",
                        Encoding.UTF8, "application/json");
                    using (var res = await _http.SendAsync(req).ConfigureAwait(false))
                    {
                        var text = await res.Content.ReadAsStringAsync().ConfigureAwait(false);
                        if (!res.IsSuccessStatusCode)
                            return new UsernameResult
                            {
                                Ok = false,
                                Reason = "NETWORK",
                                Error = (int)res.StatusCode + " " + ErrorCode(text),
                            };
                        using (var doc = JsonDocument.Parse(text))
                        {
                            var root = doc.RootElement;
                            return new UsernameResult
                            {
                                Ok = Bool(root, "ok"),
                                Reason = Str(root, "reason"),
                                Username = Str(root, "username"),
                                Unchanged = Bool(root, "unchanged"),
                            };
                        }
                    }
                }
            }
            catch (Exception ex)
            {
                return new UsernameResult { Ok = false, Reason = "NETWORK", Error = ex.Message };
            }
        }

        /// <summary>Refresh an expired session (GoTrue refresh token grant).</summary>
        public async Task<LoginResult> RefreshAsync(string refreshToken)
        {
            var body = "{\"refresh_token\":" + JsonString(refreshToken) + "}";
            try
            {
                using (var req = new HttpRequestMessage(HttpMethod.Post,
                    _baseUrl + "/auth/v1/token?grant_type=refresh_token"))
                {
                    req.Headers.Add("apikey", _anonKey);
                    req.Content = new StringContent(body, Encoding.UTF8, "application/json");
                    using (var res = await _http.SendAsync(req).ConfigureAwait(false))
                    {
                        var text = await res.Content.ReadAsStringAsync().ConfigureAwait(false);
                        if (!res.IsSuccessStatusCode)
                            return new LoginResult { Outcome = LoginOutcome.InvalidCredentials, Error = ErrorCode(text) };
                        var session = ParseTokens(text, out var parseError);
                        if (session == null)
                            return new LoginResult { Outcome = LoginOutcome.BadResponse, Error = parseError };
                        return new LoginResult { Outcome = LoginOutcome.Ok, Session = session };
                    }
                }
            }
            catch (Exception ex)
            {
                return new LoginResult { Outcome = LoginOutcome.Network, Error = ex.Message };
            }
        }

        /// <summary>
        /// Read a GoTrue token response or the edge function's session-only
        /// response. The user id comes from the access token's sub claim: the
        /// edge function deliberately returns no user object.
        /// </summary>
        internal static AuthSession ParseTokens(string json, out string error)
        {
            error = null;
            if (string.IsNullOrEmpty(json)) { error = "empty response"; return null; }
            try
            {
                using (var doc = JsonDocument.Parse(json))
                {
                    var root = doc.RootElement;
                    string access = Str(root, "access_token");
                    string refresh = Str(root, "refresh_token");
                    if (string.IsNullOrEmpty(access) || string.IsNullOrEmpty(refresh))
                    {
                        error = "missing tokens";
                        return null;
                    }
                    int expiresIn = 3600;
                    JsonElement ex;
                    if (root.TryGetProperty("expires_in", out ex) && ex.ValueKind == JsonValueKind.Number)
                        ex.TryGetInt32(out expiresIn);
                    string email = null;
                    string userId = SubFromJwt(access);
                    JsonElement user;
                    if (root.TryGetProperty("user", out user) && user.ValueKind == JsonValueKind.Object)
                    {
                        userId = Str(user, "id") ?? userId;
                        email = Str(user, "email");
                    }
                    return new AuthSession
                    {
                        AccessToken = access,
                        RefreshToken = refresh,
                        ExpiresAtUtc = DateTimeOffset.UtcNow.AddSeconds(expiresIn),
                        UserId = userId,
                        Email = email,
                    };
                }
            }
            catch (Exception ex2)
            {
                error = ex2.Message;
                return null;
            }
        }

        /// <summary>Read the sub claim out of a JWT without verifying it (the server already did).</summary>
        internal static string SubFromJwt(string jwt)
        {
            try
            {
                var parts = (jwt ?? "").Split('.');
                if (parts.Length < 2) return null;
                var payload = parts[1].Replace('-', '+').Replace('_', '/');
                switch (payload.Length % 4)
                {
                    case 2: payload += "=="; break;
                    case 3: payload += "="; break;
                }
                var bytes = Convert.FromBase64String(payload);
                using (var doc = JsonDocument.Parse(Encoding.UTF8.GetString(bytes)))
                {
                    return Str(doc.RootElement, "sub");
                }
            }
            catch
            {
                return null;
            }
        }

        private static string SignUpReason(HttpStatusCode status, string body)
        {
            var code = ErrorCode(body);
            if ((int)status == 422 || (code != null && code.IndexOf("already registered", StringComparison.OrdinalIgnoreCase) >= 0))
                return "EMAIL_TAKEN";
            if (code != null && code.IndexOf("password", StringComparison.OrdinalIgnoreCase) >= 0)
                return "WEAK_PASSWORD";
            if (code != null && code.IndexOf("email", StringComparison.OrdinalIgnoreCase) >= 0)
                return "INVALID_EMAIL";
            return "SIGNUP_FAILED";
        }

        private static string ErrorCode(string body)
        {
            if (string.IsNullOrEmpty(body)) return null;
            try
            {
                using (var doc = JsonDocument.Parse(body))
                {
                    var root = doc.RootElement;
                    string[] names = { "error", "error_description", "msg", "message" };
                    foreach (var n in names)
                    {
                        var v = Str(root, n);
                        if (!string.IsNullOrEmpty(v)) return v;
                    }
                    return null;
                }
            }
            catch
            {
                return body.Length > 200 ? body.Substring(0, 200) : body;
            }
        }

        internal static string JsonString(string s)
        {
            if (s == null) return "null";
            var sb = new StringBuilder("\"");
            foreach (var c in s)
            {
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    default:
                        if (c < ' ') sb.Append("\\u").Append(((int)c).ToString("x4"));
                        else sb.Append(c);
                        break;
                }
            }
            return sb.Append('"').ToString();
        }

        private static bool Bool(JsonElement el, string name)
        {
            JsonElement v;
            return el.TryGetProperty(name, out v) && v.ValueKind == JsonValueKind.True;
        }

        private static string Str(JsonElement el, string name)
        {
            JsonElement v;
            return el.TryGetProperty(name, out v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
        }
    }
}
