using System.Net;
using System.Net.Http;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Auth;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// Cashier accounts: sign-in goes through the auth-login-identifier edge
    /// function (session tokens only), sign-up makes a platform customer, and
    /// the username is claimed through cashier_set_username (625).
    /// </summary>
    public sealed class AccountServiceTests
    {
        // {"sub":"user-1"} payload, unsigned: the server already verified the real token.
        private const string Jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJ1c2VyLTEifQ.sig";

        private static AccountService Service(StubHandler handler)
        {
            return new AccountService("https://demo.supabase.co", "anon-key", new HttpClient(handler));
        }

        [Fact]
        public async Task Sign_in_posts_the_identifier_to_the_edge_function_and_reads_the_sub_claim()
        {
            var handler = new StubHandler().Ok(
                "{\"access_token\":\"" + Jwt + "\",\"refresh_token\":\"r1\",\"expires_in\":3600,\"token_type\":\"bearer\"}");
            var res = await Service(handler).SignInAsync("01555570885", "secret");

            Assert.True(res.Ok);
            Assert.Equal("user-1", res.Session.UserId);
            Assert.Equal("r1", res.Session.RefreshToken);
            Assert.False(res.Session.IsExpired(System.DateTimeOffset.UtcNow));
            Assert.Contains("/functions/v1/auth-login-identifier", handler.Requests[0].Url);
            Assert.Contains("\"identifier\":\"01555570885\"", handler.Requests[0].Body);
            Assert.DoesNotContain("email", handler.Requests[0].Body);
        }

        [Fact]
        public async Task A_wrong_password_is_reported_as_invalid_credentials()
        {
            var handler = new StubHandler().Respond(HttpStatusCode.Unauthorized, "{\"error\":\"invalid_credentials\"}");
            var res = await Service(handler).SignInAsync("shop_owner", "nope");
            Assert.Equal(LoginOutcome.InvalidCredentials, res.Outcome);
            Assert.False(res.Ok);
        }

        [Fact]
        public async Task Lockout_is_reported_as_too_many_attempts()
        {
            var handler = new StubHandler().Respond((HttpStatusCode)429, "{\"error\":\"too_many_attempts\"}");
            var res = await Service(handler).SignInAsync("shop_owner", "nope");
            Assert.Equal(LoginOutcome.TooManyAttempts, res.Outcome);
        }

        [Fact]
        public async Task An_undeployed_login_function_is_named_as_such()
        {
            var handler = new StubHandler().Respond(HttpStatusCode.NotFound, "{}");
            var res = await Service(handler).SignInAsync("shop_owner", "secret");
            Assert.Equal(LoginOutcome.NotDeployed, res.Outcome);
        }

        [Fact]
        public async Task Server_trouble_is_not_reported_as_a_bad_password()
        {
            var handler = new StubHandler().Respond(HttpStatusCode.ServiceUnavailable, "{\"error\":\"temporarily_unavailable\"}");
            var res = await Service(handler).SignInAsync("shop_owner", "secret");
            Assert.Equal(LoginOutcome.Unavailable, res.Outcome);
        }

        [Fact]
        public async Task Sign_up_returns_a_session_and_sends_the_profile_metadata()
        {
            var handler = new StubHandler().Ok(
                "{\"access_token\":\"" + Jwt + "\",\"refresh_token\":\"r2\",\"expires_in\":3600," +
                "\"user\":{\"id\":\"user-1\",\"email\":\"owner@shop.eg\"}}");
            var res = await Service(handler).SignUpAsync("owner@shop.eg", "secret1", "أحمد", "01000000000");

            Assert.True(res.Ok);
            Assert.Equal("owner@shop.eg", res.Session.Email);
            Assert.Contains("/auth/v1/signup", handler.Requests[0].Url);
            Assert.Contains("\"full_name\":\"أحمد\"", handler.Requests[0].Body);
            Assert.Contains("\"phone\":\"01000000000\"", handler.Requests[0].Body);
        }

        [Fact]
        public async Task Sign_up_that_needs_email_confirmation_returns_no_session()
        {
            var handler = new StubHandler().Ok("{\"id\":\"user-9\",\"email\":\"owner@shop.eg\"}");
            var res = await Service(handler).SignUpAsync("owner@shop.eg", "secret1", "أحمد", "01000000000");
            Assert.True(res.Ok);
            Assert.True(res.NeedsEmailConfirm);
            Assert.Null(res.Session);
        }

        [Fact]
        public async Task A_taken_email_is_reported_as_such()
        {
            var handler = new StubHandler().Respond((HttpStatusCode)422,
                "{\"code\":422,\"msg\":\"User already registered\"}");
            var res = await Service(handler).SignUpAsync("owner@shop.eg", "secret1", "أحمد", "01000000000");
            Assert.False(res.Ok);
            Assert.Equal("EMAIL_TAKEN", res.Reason);
        }

        [Fact]
        public async Task A_taken_username_is_reported_instead_of_a_quiet_success()
        {
            var handler = new StubHandler()
                .Ok("{\"access_token\":\"" + Jwt + "\",\"refresh_token\":\"r2\",\"expires_in\":3600}")
                .Ok("{\"ok\":false,\"reason\":\"USERNAME_TAKEN\"}");
            var res = await Service(handler).SignUpAsync("owner@shop.eg", "secret1", "أحمد", "01000000000", "ahmed_shop");

            Assert.True(res.Ok);                 // the account exists
            Assert.NotNull(res.Session);
            Assert.False(res.UsernameClaimed);   // but the login name does not
            Assert.Equal("USERNAME_TAKEN", res.UsernameReason);
            Assert.Contains("/rest/v1/rpc/cashier_set_username", handler.Requests[1].Url);
        }

        [Fact]
        public async Task A_good_username_is_claimed_during_sign_up()
        {
            var handler = new StubHandler()
                .Ok("{\"access_token\":\"" + Jwt + "\",\"refresh_token\":\"r2\",\"expires_in\":3600}")
                .Ok("{\"ok\":true,\"username\":\"ahmed_shop\"}");
            var res = await Service(handler).SignUpAsync("owner@shop.eg", "secret1", "أحمد", "01000000000", "ahmed_shop");

            Assert.True(res.UsernameClaimed);
            Assert.Null(res.UsernameReason);
        }

        [Fact]
        public async Task A_username_waits_for_the_email_confirmation_when_there_is_no_session()
        {
            var handler = new StubHandler().Ok("{\"id\":\"user-9\",\"email\":\"owner@shop.eg\"}");
            var res = await Service(handler).SignUpAsync("owner@shop.eg", "secret1", "أحمد", "01000000000", "ahmed_shop");

            Assert.True(res.NeedsEmailConfirm);
            Assert.False(res.UsernameClaimed);
            Assert.Equal("EMAIL_CONFIRM_REQUIRED", res.UsernameReason);
            Assert.Single(handler.Requests); // no claim attempted without a session
        }

        [Fact]
        public async Task A_username_claim_calls_the_rpc_and_reports_the_reason()
        {
            var ok = new StubHandler().Ok("{\"ok\":true,\"username\":\"shop_owner1\"}");
            var res = await Service(ok).SetUsernameAsync(
                new AuthSession { AccessToken = Jwt, RefreshToken = "r", UserId = "user-1" }, "shop_owner1");
            Assert.True(res.Ok);
            Assert.Equal("shop_owner1", res.Username);
            Assert.Contains("/rest/v1/rpc/cashier_set_username", ok.Requests[0].Url);
            Assert.Contains("\"p_username\":\"shop_owner1\"", ok.Requests[0].Body);

            var taken = new StubHandler().Ok("{\"ok\":false,\"reason\":\"USERNAME_TAKEN\"}");
            var res2 = await Service(taken).SetUsernameAsync(
                new AuthSession { AccessToken = Jwt, RefreshToken = "r", UserId = "user-1" }, "shop_owner1");
            Assert.False(res2.Ok);
            Assert.Equal("USERNAME_TAKEN", res2.Reason);
        }

        [Fact]
        public async Task A_username_claim_without_a_session_is_refused_locally()
        {
            var handler = new StubHandler();
            var res = await Service(handler).SetUsernameAsync(null, "shop_owner1");
            Assert.False(res.Ok);
            Assert.Equal("NOT_SIGNED_IN", res.Reason);
            Assert.Empty(handler.Requests);
        }

        [Fact]
        public async Task Refresh_returns_a_new_session()
        {
            var handler = new StubHandler().Ok(
                "{\"access_token\":\"" + Jwt + "\",\"refresh_token\":\"r3\",\"expires_in\":3600}");
            var res = await Service(handler).RefreshAsync("r2");
            Assert.True(res.Ok);
            Assert.Equal("r3", res.Session.RefreshToken);
            Assert.Contains("grant_type=refresh_token", handler.Requests[0].Url);
        }
    }
}
