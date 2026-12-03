using System;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Auth;

namespace Delwaqty.Pos.Core.Staff
{
    public enum StaffPasswordOutcome
    {
        Ok = 0,
        /// <summary>Too weak, or the same as the one-time password (the server's rules).</summary>
        Rejected = 1,
        /// <summary>The held session ran out: the person signs in again with the one-time password.</summary>
        SessionExpired = 2,
        RateLimited = 3,
        Network = 4,
        Unavailable = 5,
        /// <summary>The password was written but the server could not confirm the change.</summary>
        NotVerified = 6,
        /// <summary>The password and the barrier are done, but the final sign-in did not complete.</summary>
        SignInAfterFailed = 7,
        Other = 8,
    }

    public sealed class StaffPasswordResult
    {
        public StaffPasswordOutcome Outcome;
        /// <summary>True once the server accepted the new password (so a retry need not rewrite it).</summary>
        public bool PasswordWritten;
        public bool Ok { get { return Outcome == StaffPasswordOutcome.Ok; } }
    }

    /// <summary>Set a new password with the staff's own session, then clear the must-change barrier.</summary>
    public interface IStaffPasswordApi
    {
        /// <summary>newPassword null means "already written, only clear the barrier".</summary>
        Task<StaffPasswordResult> ChangeAsync(AuthSession session, string newPassword);
    }

    /// <summary>Client-side checks only. The server has the final word.</summary>
    public static class StaffPasswordRules
    {
        public const int MinLength = 8;
        /// <summary>GoTrue hashes with bcrypt, which uses at most 72 bytes.</summary>
        public const int MaxBytes = 72;

        public enum Problem { None, TooShort, TooLong, Mismatch, SameAsOld }

        public static Problem Check(string newPassword, string confirm, string oldPassword)
        {
            newPassword = newPassword ?? "";
            if (newPassword.Length < MinLength) return Problem.TooShort;
            if (Encoding.UTF8.GetByteCount(newPassword) > MaxBytes) return Problem.TooLong;
            if (!string.Equals(newPassword, confirm ?? "", StringComparison.Ordinal)) return Problem.Mismatch;
            if (string.Equals(newPassword, oldPassword ?? "", StringComparison.Ordinal)) return Problem.SameAsOld;
            return Problem.None;
        }

        public static string MessageFor(Problem p)
        {
            switch (p)
            {
                case Problem.TooShort: return "كلمة المرور قصيرة. استخدم 8 أحرف على الأقل.";
                case Problem.TooLong: return "كلمة المرور طويلة جدا.";
                case Problem.Mismatch: return "كلمتا المرور غير متطابقتين.";
                case Problem.SameAsOld: return "اختر كلمة مرور مختلفة عن كلمة المرور المؤقتة.";
                default: return null;
            }
        }
    }

    /// <summary>
    /// PUT {auth}/user with the staff's token (GoTrue changes the caller's own password), then
    /// POST rpc/staff_password_changed with the same token (444: it clears must_change_password
    /// only when the stored password digest really changed). Neither call sends or logs the
    /// password anywhere but the PUT body.
    /// </summary>
    public sealed class StaffPasswordClient : IStaffPasswordApi
    {
        private readonly HttpClient _http;
        private readonly string _baseUrl;
        private readonly string _anonKey;

        public StaffPasswordClient(string baseUrl, string anonKey, HttpClient http = null)
        {
            _baseUrl = (baseUrl ?? "").TrimEnd('/');
            _anonKey = anonKey;
            _http = http ?? new HttpClient();
        }

        public async Task<StaffPasswordResult> ChangeAsync(AuthSession session, string newPassword)
        {
            if (session == null || string.IsNullOrEmpty(session.AccessToken))
                return new StaffPasswordResult { Outcome = StaffPasswordOutcome.SessionExpired };
            var written = false;
            try
            {
                if (newPassword != null)
                {
                    var put = await Send(HttpMethod.Put, "/auth/v1/user", session.AccessToken,
                        JsonSerializer.Serialize(new System.Collections.Generic.Dictionary<string, object> { ["password"] = newPassword }))
                        .ConfigureAwait(false);
                    var o = MapPut(put.Item1, put.Item2);
                    if (o != StaffPasswordOutcome.Ok) return new StaffPasswordResult { Outcome = o };
                    written = true;
                }
                var rpc = await Send(HttpMethod.Post, "/rest/v1/rpc/staff_password_changed", session.AccessToken, "{}")
                    .ConfigureAwait(false);
                return new StaffPasswordResult { Outcome = MapRpc(rpc.Item1, rpc.Item2), PasswordWritten = written };
            }
            catch (HttpRequestException) { return new StaffPasswordResult { Outcome = StaffPasswordOutcome.Network, PasswordWritten = written }; }
            catch (TaskCanceledException) { return new StaffPasswordResult { Outcome = StaffPasswordOutcome.Network, PasswordWritten = written }; }
        }

        private async Task<Tuple<HttpStatusCode, string>> Send(HttpMethod method, string path, string token, string body)
        {
            using (var req = new HttpRequestMessage(method, _baseUrl + path))
            {
                req.Headers.Add("apikey", _anonKey);
                req.Headers.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", token);
                req.Content = new StringContent(body, Encoding.UTF8, "application/json");
                using (var res = await _http.SendAsync(req).ConfigureAwait(false))
                {
                    var text = await res.Content.ReadAsStringAsync().ConfigureAwait(false);
                    return Tuple.Create(res.StatusCode, text ?? "");
                }
            }
        }

        private static StaffPasswordOutcome MapPut(HttpStatusCode code, string body)
        {
            if ((int)code >= 200 && (int)code < 300) return StaffPasswordOutcome.Ok;
            if (code == HttpStatusCode.Unauthorized || code == HttpStatusCode.Forbidden) return StaffPasswordOutcome.SessionExpired;
            if ((int)code == 429) return StaffPasswordOutcome.RateLimited;
            if ((int)code == 422 || code == HttpStatusCode.BadRequest) return StaffPasswordOutcome.Rejected;
            if ((int)code >= 500) return StaffPasswordOutcome.Unavailable;
            return StaffPasswordOutcome.Other;
        }

        private static StaffPasswordOutcome MapRpc(HttpStatusCode code, string body)
        {
            if ((int)code >= 200 && (int)code < 300) return StaffPasswordOutcome.Ok;
            if (code == HttpStatusCode.Unauthorized) return StaffPasswordOutcome.SessionExpired;
            if (body.IndexOf("password change not verified", StringComparison.OrdinalIgnoreCase) >= 0)
                return StaffPasswordOutcome.NotVerified;
            if (body.IndexOf("rate limited", StringComparison.OrdinalIgnoreCase) >= 0 || (int)code == 429)
                return StaffPasswordOutcome.RateLimited;
            if ((int)code >= 500) return StaffPasswordOutcome.Unavailable;
            return StaffPasswordOutcome.Other;
        }
    }
}
