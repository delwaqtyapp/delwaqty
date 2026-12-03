using System;
using System.Collections.Generic;
using System.Net;
using System.Net.Http;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Auth;
using Delwaqty.Pos.Core.Staff;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class StaffPasswordTests
    {
        private const string Pull =
            "{\"enabled\":true,\"staff\":[" +
            "{\"id\":\"s3\",\"username\":\"new\",\"full_name\":\"New\",\"role\":\"cashier\",\"branch_id\":\"b1\",\"is_active\":true,\"must_change_password\":true,\"flags\":{}}]}";

        private static AuthSession Sess(string tag) { return new AuthSession { AccessToken = "tok-" + tag, RefreshToken = "r-" + tag }; }

        private sealed class ScriptedAuth : IStaffAuth
        {
            public readonly Queue<StaffLoginResult> Results = new Queue<StaffLoginResult>();
            public readonly List<string> Passwords = new List<string>();
            public Task<StaffLoginResult> SignInAsync(string merchantId, string username, string password)
            { Passwords.Add(password); return Task.FromResult(Results.Dequeue()); }
        }

        private sealed class ScriptedPasswords : IStaffPasswordApi
        {
            public readonly Queue<StaffPasswordResult> Results = new Queue<StaffPasswordResult>();
            public readonly List<string> Sent = new List<string>();
            public readonly List<string> Tokens = new List<string>();
            public Task<StaffPasswordResult> ChangeAsync(AuthSession s, string newPassword)
            { Sent.Add(newPassword); Tokens.Add(s.AccessToken); return Task.FromResult(Results.Dequeue()); }
        }

        private static StaffLoginResult Login(bool must, string tag, string staffId = "s3")
        {
            return new StaffLoginResult { Outcome = StaffLoginOutcome.Ok, Session = Sess(tag), StaffId = staffId, MustChangePassword = must };
        }

        private static StaffPasswordResult Pw(StaffPasswordOutcome o, bool written)
        {
            return new StaffPasswordResult { Outcome = o, PasswordWritten = written };
        }

        [Fact]
        public void Rules_Check_Length_Bytes_Match_And_Same_As_Old()
        {
            Assert.Equal(StaffPasswordRules.Problem.TooShort, StaffPasswordRules.Check("short", "short", "x"));
            Assert.Equal(StaffPasswordRules.Problem.TooLong, StaffPasswordRules.Check(new string('a', 73), new string('a', 73), "x"));
            // 40 two-byte characters = 80 bytes: too long even though only 40 chars
            Assert.Equal(StaffPasswordRules.Problem.TooLong, StaffPasswordRules.Check(new string('\u0634', 40), new string('\u0634', 40), "x"));
            Assert.Equal(StaffPasswordRules.Problem.Mismatch, StaffPasswordRules.Check("longenough1", "longenough2", "x"));
            Assert.Equal(StaffPasswordRules.Problem.SameAsOld, StaffPasswordRules.Check("OneTime123", "OneTime123", "OneTime123"));
            Assert.Equal(StaffPasswordRules.Problem.None, StaffPasswordRules.Check("MyOwnPass9", "MyOwnPass9", "OneTime123"));
            Assert.NotNull(StaffPasswordRules.MessageFor(StaffPasswordRules.Problem.TooShort));
            Assert.Null(StaffPasswordRules.MessageFor(StaffPasswordRules.Problem.None));
        }

        [Fact]
        public async Task Login_Client_Reads_The_Must_Change_Flag()
        {
            var stub = new StubHandler()
                .Ok("{\"access_token\":\"a\",\"refresh_token\":\"r\",\"expires_in\":600,\"staff_id\":\"s3\",\"must_change_password\":true}")
                .Ok("{\"access_token\":\"a\",\"refresh_token\":\"r\",\"expires_in\":600,\"staff_id\":\"s3\",\"must_change_password\":false}")
                .Ok("{\"access_token\":\"a\",\"refresh_token\":\"r\",\"expires_in\":600}");
            var c = new CashierStaffLoginClient("https://x.supabase.co", "anon", new HttpClient(stub));
            Assert.True((await c.SignInAsync("m", "new", "pw")).MustChangePassword);
            Assert.False((await c.SignInAsync("m", "new", "pw")).MustChangePassword);
            Assert.False((await c.SignInAsync("m", "new", "pw")).MustChangePassword);
        }

        [Fact]
        public async Task Client_Writes_The_Password_Then_Clears_The_Barrier_With_The_Staff_Token()
        {
            var stub = new StubHandler().Ok("{}").Ok("");
            var client = new StaffPasswordClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var res = await client.ChangeAsync(Sess("a"), "MyOwnPass9");
            Assert.True(res.Ok);
            Assert.True(res.PasswordWritten);
            Assert.Equal(HttpMethod.Put, stub.Requests[0].Method);
            Assert.EndsWith("/auth/v1/user", stub.Requests[0].Url);
            Assert.Contains("MyOwnPass9", stub.Requests[0].Body);
            Assert.Equal(HttpMethod.Post, stub.Requests[1].Method);
            Assert.EndsWith("/rest/v1/rpc/staff_password_changed", stub.Requests[1].Url);
            Assert.DoesNotContain("MyOwnPass9", stub.Requests[1].Body);
        }

        [Fact]
        public async Task Client_Retry_With_Null_Password_Only_Clears_The_Barrier()
        {
            var stub = new StubHandler().Ok("");
            var client = new StaffPasswordClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var res = await client.ChangeAsync(Sess("a"), null);
            Assert.True(res.Ok);
            Assert.False(res.PasswordWritten);
            Assert.Single(stub.Requests);
            Assert.Contains("staff_password_changed", stub.Requests[0].Url);
        }

        [Fact]
        public async Task Client_Maps_Failures_And_Never_Calls_The_Rpc_After_A_Failed_Write()
        {
            var map = new List<(HttpStatusCode, StaffPasswordOutcome)>
            {
                ((HttpStatusCode)422, StaffPasswordOutcome.Rejected),
                (HttpStatusCode.BadRequest, StaffPasswordOutcome.Rejected),
                (HttpStatusCode.Unauthorized, StaffPasswordOutcome.SessionExpired),
                ((HttpStatusCode)429, StaffPasswordOutcome.RateLimited),
                (HttpStatusCode.BadGateway, StaffPasswordOutcome.Unavailable),
            };
            foreach (var m in map)
            {
                var stub = new StubHandler().Respond(m.Item1, "{\"msg\":\"x\"}");
                var res = await new StaffPasswordClient("https://x.supabase.co", "anon", new HttpClient(stub)).ChangeAsync(Sess("a"), "MyOwnPass9");
                Assert.Equal(m.Item2, res.Outcome);
                Assert.False(res.PasswordWritten);
                Assert.Single(stub.Requests);
            }
            // password written, barrier refused: written stays true so a retry skips the write
            var stub2 = new StubHandler().Ok("{}").Respond(HttpStatusCode.BadRequest, "{\"message\":\"password change not verified\"}");
            var r2 = await new StaffPasswordClient("https://x.supabase.co", "anon", new HttpClient(stub2)).ChangeAsync(Sess("a"), "MyOwnPass9");
            Assert.Equal(StaffPasswordOutcome.NotVerified, r2.Outcome);
            Assert.True(r2.PasswordWritten);
            // no session at all
            var r3 = await new StaffPasswordClient("https://x.supabase.co", "anon", new HttpClient(new StubHandler())).ChangeAsync(null, "MyOwnPass9");
            Assert.Equal(StaffPasswordOutcome.SessionExpired, r3.Outcome);
        }

        [Fact]
        public async Task One_Time_Password_Session_Is_Held_Aside_Not_Signed_In()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var auth = new ScriptedAuth(); auth.Results.Enqueue(Login(true, "one"));
            var mgr = new StaffSessionManager(auth, () => roster, new ScriptedPasswords());
            var res = await mgr.SignInAsync("m", roster.FindById("s3"), "OneTime1");
            Assert.True(res.Ok);
            Assert.True(res.MustChangePassword);
            Assert.True(mgr.NeedsNewPassword);
            Assert.False(mgr.IsStaffSignedIn);
            Assert.Null(mgr.ActingStaffId);
            Assert.Null(mgr.Session);
            Assert.Equal("s3", mgr.PendingMember.Id);
        }

        [Fact]
        public async Task Completing_The_First_Password_Signs_In_Again_With_The_New_One()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var auth = new ScriptedAuth(); auth.Results.Enqueue(Login(true, "one")); auth.Results.Enqueue(Login(false, "two"));
            var pws = new ScriptedPasswords(); pws.Results.Enqueue(Pw(StaffPasswordOutcome.Ok, true));
            var mgr = new StaffSessionManager(auth, () => roster, pws);
            await mgr.SignInAsync("m", roster.FindById("s3"), "OneTime1");
            var done = await mgr.CompleteFirstPasswordAsync("m", "MyOwnPass9");
            Assert.True(done.Ok);
            Assert.Equal("tok-one", pws.Tokens[0]);                 // changed with the held session
            Assert.Equal("MyOwnPass9", pws.Sent[0]);
            Assert.Equal(new[] { "OneTime1", "MyOwnPass9" }, auth.Passwords.ToArray());
            Assert.True(mgr.IsStaffSignedIn);
            Assert.Equal("s3", mgr.ActingStaffId);
            Assert.Equal("tok-two", mgr.Session.AccessToken);       // the fresh session, not the held one
            Assert.False(mgr.NeedsNewPassword);
        }

        [Fact]
        public async Task Retry_After_A_Failed_Final_Sign_In_Does_Not_Rewrite_The_Password()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var auth = new ScriptedAuth();
            auth.Results.Enqueue(Login(true, "one"));
            auth.Results.Enqueue(new StaffLoginResult { Outcome = StaffLoginOutcome.Network });
            auth.Results.Enqueue(Login(false, "two"));
            var pws = new ScriptedPasswords();
            pws.Results.Enqueue(Pw(StaffPasswordOutcome.Ok, true));
            pws.Results.Enqueue(Pw(StaffPasswordOutcome.Ok, false));
            var mgr = new StaffSessionManager(auth, () => roster, pws);
            await mgr.SignInAsync("m", roster.FindById("s3"), "OneTime1");
            var first = await mgr.CompleteFirstPasswordAsync("m", "MyOwnPass9");
            Assert.Equal(StaffPasswordOutcome.SignInAfterFailed, first.Outcome);
            Assert.True(mgr.NeedsNewPassword);
            var second = await mgr.CompleteFirstPasswordAsync("m", "MyOwnPass9");
            Assert.True(second.Ok);
            Assert.Equal("MyOwnPass9", pws.Sent[0]);
            Assert.Null(pws.Sent[1]);                                // only the barrier call the second time
        }

        [Fact]
        public async Task A_Different_Password_On_Retry_Is_Written_Again()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var auth = new ScriptedAuth(); auth.Results.Enqueue(Login(true, "one"));
            auth.Results.Enqueue(new StaffLoginResult { Outcome = StaffLoginOutcome.Network });
            auth.Results.Enqueue(Login(false, "two"));
            var pws = new ScriptedPasswords();
            pws.Results.Enqueue(Pw(StaffPasswordOutcome.Ok, true));
            pws.Results.Enqueue(Pw(StaffPasswordOutcome.Ok, true));
            var mgr = new StaffSessionManager(auth, () => roster, pws);
            await mgr.SignInAsync("m", roster.FindById("s3"), "OneTime1");
            await mgr.CompleteFirstPasswordAsync("m", "MyOwnPass9");
            Assert.True((await mgr.CompleteFirstPasswordAsync("m", "AnotherPass7")).Ok);
            Assert.Equal("AnotherPass7", pws.Sent[1]);
        }

        [Fact]
        public async Task Failures_Never_Sign_In_And_An_Expired_Session_Clears_The_Pending_State()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var auth = new ScriptedAuth(); auth.Results.Enqueue(Login(true, "one"));
            var pws = new ScriptedPasswords();
            pws.Results.Enqueue(Pw(StaffPasswordOutcome.Rejected, false));
            pws.Results.Enqueue(Pw(StaffPasswordOutcome.SessionExpired, false));
            var mgr = new StaffSessionManager(auth, () => roster, pws);
            await mgr.SignInAsync("m", roster.FindById("s3"), "OneTime1");
            Assert.Equal(StaffPasswordOutcome.Rejected, (await mgr.CompleteFirstPasswordAsync("m", "weakweak1")).Outcome);
            Assert.True(mgr.NeedsNewPassword);
            Assert.False(mgr.IsStaffSignedIn);
            Assert.Equal(StaffPasswordOutcome.SessionExpired, (await mgr.CompleteFirstPasswordAsync("m", "weakweak1")).Outcome);
            Assert.False(mgr.NeedsNewPassword);
            Assert.False(mgr.IsStaffSignedIn);
            Assert.Equal(1, auth.Passwords.Count);                   // no second sign-in was attempted
        }

        [Fact]
        public async Task The_Final_Sign_In_Must_Be_The_Same_Person_And_Not_Flagged_Again()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            foreach (var bad in new[] { Login(false, "x", "someone-else"), Login(true, "x") })
            {
                var auth = new ScriptedAuth(); auth.Results.Enqueue(Login(true, "one")); auth.Results.Enqueue(bad);
                var pws = new ScriptedPasswords(); pws.Results.Enqueue(Pw(StaffPasswordOutcome.Ok, true));
                var mgr = new StaffSessionManager(auth, () => roster, pws);
                await mgr.SignInAsync("m", roster.FindById("s3"), "OneTime1");
                Assert.Equal(StaffPasswordOutcome.SignInAfterFailed, (await mgr.CompleteFirstPasswordAsync("m", "MyOwnPass9")).Outcome);
                Assert.False(mgr.IsStaffSignedIn);
            }
        }

        [Fact]
        public async Task SignOut_Drops_The_Pending_Session_And_Complete_Needs_One()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var auth = new ScriptedAuth(); auth.Results.Enqueue(Login(true, "one"));
            var mgr = new StaffSessionManager(auth, () => roster, new ScriptedPasswords());
            await mgr.SignInAsync("m", roster.FindById("s3"), "OneTime1");
            mgr.SignOut();
            Assert.False(mgr.NeedsNewPassword);
            Assert.Equal(StaffPasswordOutcome.Other, (await mgr.CompleteFirstPasswordAsync("m", "MyOwnPass9")).Outcome);
        }
    
        [Fact]
        public async Task Factory_Wires_The_Password_Client_Into_The_Manager()
        {
            var roster = StaffRoster.Parse(Pull, DateTimeOffset.UtcNow);
            var stub = new StubHandler()
                .Ok("{\"access_token\":\"a\",\"refresh_token\":\"r\",\"expires_in\":600,\"staff_id\":\"s3\",\"must_change_password\":true}")
                .Ok("{}").Ok("")
                .Ok("{\"access_token\":\"b\",\"refresh_token\":\"r\",\"expires_in\":600,\"staff_id\":\"s3\"}");
            var mgr = StaffSessionFactory.Create("https://x.supabase.co", "anon", () => roster, new HttpClient(stub));
            await mgr.SignInAsync("m", roster.FindById("s3"), "OneTime1");
            Assert.True((await mgr.CompleteFirstPasswordAsync("m", "MyOwnPass9")).Ok);
            Assert.Equal("b", mgr.Session.AccessToken);
            Assert.Equal(4, stub.Requests.Count);
        }
    }
}
