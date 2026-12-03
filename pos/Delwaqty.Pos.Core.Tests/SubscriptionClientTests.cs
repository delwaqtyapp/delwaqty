using System;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Sync;
using Delwaqty.Pos.Core.Time;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The 624 client surface: prices and policy come from the server only,
    /// an unset price stays null (so the UI can say "السعر قريبا"), and the
    /// clock sync anchors the trusted time.
    /// </summary>
    public sealed class SubscriptionClientTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "sub-" + Guid.NewGuid().ToString("N"));

        private static SubscriptionClient Client(StubHandler handler)
        {
            var http = new HttpClient(handler);
            var rpc = new SyncClient("https://demo.supabase.co", "anon-key", http);
            return new SubscriptionClient(rpc);
        }

        [Fact]
        public async Task Catalog_prices_and_policy_come_from_the_server()
        {
            var handler = new StubHandler().Ok(
                "{\"plans\":[" +
                "{\"plan\":\"core_monthly\",\"label_ar\":\"شهر واحد\",\"months\":1,\"price_egp\":100}," +
                "{\"plan\":\"core_semiannual\",\"label_ar\":\"6 أشهر\",\"months\":6,\"price_egp\":null}," +
                "{\"plan\":\"core_lifetime\",\"label_ar\":\"مدى الحياة\",\"months\":null,\"price_egp\":3999}]," +
                "\"config\":{\"support_whatsapp\":\"01555570885\",\"sync_every_days\":\"3\"," +
                "\"offline_hard_stop_days\":\"5\",\"renew_grace_days\":\"3\"}," +
                "\"server_now\":\"2026-12-03T08:00:00+00:00\"}");
            var catalog = await Client(handler).FetchCatalogAsync();

            Assert.Equal(3, catalog.Plans.Count);
            Assert.Equal(100m, catalog.Find("core_monthly").PriceEgp);
            Assert.False(catalog.Find("core_semiannual").HasPrice); // owner has not set it
            Assert.True(catalog.Find("core_lifetime").IsLifetime);
            Assert.Equal("01555570885", catalog.SupportWhatsApp);
            Assert.Equal(3, catalog.SyncEveryDays);
            Assert.Equal(5, catalog.OfflineHardStopDays);
            Assert.Contains("cashier_plan_catalog", handler.Requests[0].Url);
        }

        [Fact]
        public async Task The_renew_banner_window_comes_from_the_catalog()
        {
            var handler = new StubHandler().Ok(
                "{\"plans\":[],\"config\":{\"renew_banner_days\":\"10\"},\"server_now\":\"2026-12-03T08:00:00+00:00\"}");
            var catalog = await Client(handler).FetchCatalogAsync();
            Assert.Equal(10, catalog.RenewBannerDays);

            var bare = new StubHandler().Ok("{\"plans\":[],\"config\":{}}");
            Assert.Equal(7, (await Client(bare).FetchCatalogAsync()).RenewBannerDays);
        }

        [Fact]
        public async Task A_refused_owner_activation_keeps_the_server_reason()
        {
            var handler = new StubHandler().Respond(HttpStatusCode.BadRequest,
                "{\"code\":\"P0001\",\"message\":\"USER_NOT_FOUND\",\"details\":null,\"hint\":null}");
            var res = await Client(handler).OwnerActivateAsync("01099998888", 1);
            Assert.False(res.Ok);
            Assert.Equal("USER_NOT_FOUND", res.Reason);   // a refusal, not "NETWORK"
        }

        [Fact]
        public async Task A_server_error_that_is_not_a_code_is_reported_as_the_status()
        {
            var handler = new StubHandler().Respond(HttpStatusCode.InternalServerError,
                "{\"message\":\"canceling statement due to statement timeout\"}");
            var res = await Client(handler).OwnerCreateCodeAsync(1);
            Assert.False(res.Ok);
            Assert.Equal("SERVER_500", res.Reason);
        }

        [Fact]
        public async Task The_owner_resolver_says_who_an_identifier_is()
        {
            var handler = new StubHandler().Ok(
                "{\"ok\":true,\"user_id\":\"u-1\",\"full_name\":\"أحمد محمود\",\"email\":\"a@shop.eg\"," +
                "\"username\":\"ahmed_shop\",\"phone\":\"01011112222\",\"role\":\"customer\"," +
                "\"account_status\":\"active\",\"owner_exempt\":false,\"lifetime\":false," +
                "\"plan\":\"core_bimonthly\",\"expires_at\":\"2027-02-03T08:00:00+00:00\"," +
                "\"shops\":[{\"id\":\"s1\",\"name\":\"بقالة أحمد\"}]}");
            var who = await Client(handler).OwnerResolveAsync("0101 111 2222");

            Assert.True(who.Ok);
            Assert.Equal("أحمد محمود", who.FullName);
            Assert.Equal("ahmed_shop", who.Username);
            Assert.Equal("core_bimonthly", who.Plan);
            Assert.False(who.Lifetime);
            Assert.Single(who.Shops);
            Assert.Contains("cashier_owner_resolve", handler.Requests[0].Url);
            Assert.Contains("\"p_identifier\":\"0101 111 2222\"", handler.Requests[0].Body);
        }

        [Fact]
        public async Task A_refused_resolve_keeps_the_server_reason()
        {
            var handler = new StubHandler().Respond(HttpStatusCode.BadRequest,
                "{\"code\":\"P0001\",\"message\":\"USER_NOT_FOUND\"}");
            var who = await Client(handler).OwnerResolveAsync("01099998888");
            Assert.False(who.Ok);
            Assert.Equal("USER_NOT_FOUND", who.Reason);   // the panel must not activate on a guess
        }

        [Fact]
        public async Task Owner_exemption_is_recognised_and_needs_no_code()
        {
            var handler = new StubHandler().Ok("{\"status\":\"owner_exempt\",\"server_now\":\"2026-12-03T08:00:00+00:00\"}");
            var sub = await Client(handler).MySubscriptionAsync();
            Assert.True(sub.IsOwnerExempt);
            Assert.True(sub.Entitled);
            Assert.Null(sub.DaysLeft);
        }

        [Fact]
        public async Task An_active_subscription_reports_days_left()
        {
            var handler = new StubHandler().Ok(
                "{\"status\":\"active\",\"plan\":\"core_quarterly\",\"expires_at\":\"2027-03-03T08:00:00+00:00\"," +
                "\"lifetime\":false,\"days_left\":90,\"server_now\":\"2026-12-03T08:00:00+00:00\"}");
            var sub = await Client(handler).MySubscriptionAsync();
            Assert.True(sub.IsActive);
            Assert.Equal(90, sub.DaysLeft);
            Assert.Equal("core_quarterly", sub.Plan);
        }

        [Fact]
        public async Task A_used_code_comes_back_with_its_reason()
        {
            var handler = new StubHandler().Ok("{\"ok\":false,\"reason\":\"CODE_USED\"}");
            var res = await Client(handler).RedeemCodeAsync("1234-5678-9012");
            Assert.False(res.Ok);
            Assert.Equal("CODE_USED", res.Reason);
            Assert.Contains("\"p_code\":\"1234-5678-9012\"", handler.Requests[0].Body);
        }

        [Fact]
        public async Task The_owner_gets_the_plain_code_back_once()
        {
            var handler = new StubHandler().Ok(
                "{\"ok\":true,\"code\":\"123456789012\",\"months\":3,\"plan\":\"core_quarterly\"," +
                "\"expires_at\":\"2026-12-02T08:00:00+00:00\"}");
            var res = await Client(handler).OwnerCreateCodeAsync(3);
            Assert.True(res.Ok);
            Assert.Equal("123456789012", res.Code);
            Assert.Equal("core_quarterly", res.Plan);
        }

        [Fact]
        public async Task Lifetime_activation_is_sent_as_null_months()
        {
            var handler = new StubHandler().Ok("{\"ok\":true,\"plan\":\"core_lifetime\",\"already_lifetime\":false}");
            var res = await Client(handler).OwnerActivateAsync("cashier624cust", null);
            Assert.True(res.Ok);
            Assert.Contains("\"p_months\":null", handler.Requests[0].Body);
            Assert.Contains("cashier_owner_activate", handler.Requests[0].Url);
        }

        [Fact]
        public async Task A_server_error_is_reported_as_the_status_not_as_a_network_failure()
        {
            var handler = new StubHandler().Respond(System.Net.HttpStatusCode.InternalServerError, "{}");
            var res = await Client(handler).RedeemCodeAsync("000000000000");
            Assert.False(res.Ok);
            Assert.Equal("SERVER_500", res.Reason);
        }

        [Fact]
        public async Task A_dead_connection_is_reported_as_network_and_never_thrown()
        {
            var handler = new StubHandler().Fail(new HttpRequestException("no route to host"));
            var res = await Client(handler).RedeemCodeAsync("000000000000");
            Assert.False(res.Ok);
            Assert.Equal("NETWORK", res.Reason);

            var resolve = await Client(new StubHandler().Fail(new HttpRequestException("down")))
                .OwnerResolveAsync("ahmed_shop");
            Assert.False(resolve.Ok);
            Assert.Equal("NETWORK", resolve.Reason);
        }

        [Fact]
        public async Task Syncing_anchors_the_trusted_clock()
        {
            var handler = new StubHandler().Ok("\"2026-12-03T08:00:00+00:00\"");
            var guard = new ServerClockGuard(_dir, LocalLicenseSeal.NewDeviceKey(), "dev-1");
            var decision = await Client(handler).SyncClockAsync(guard);
            Assert.Equal(ClockStatus.Ok, decision.Status);
            Assert.True(decision.AllowUse);
            Assert.InRange(decision.TrustedNowUtc.UtcDateTime,
                new DateTime(2026, 12, 3, 7, 59, 0, DateTimeKind.Utc),
                new DateTime(2026, 12, 3, 8, 1, 0, DateTimeKind.Utc));
        }

        public void Dispose()
        {
            try { if (Directory.Exists(_dir)) Directory.Delete(_dir, true); } catch { }
        }
    }
}
