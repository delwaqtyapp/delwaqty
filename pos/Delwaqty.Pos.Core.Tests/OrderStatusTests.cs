using System.Net;
using System.Net.Http;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Orders;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class OrderStatusTests
    {
        private const string ListOk =
            "{\"ok\":true,\"pending_count\":1,\"orders\":[" +
            "{\"id\":\"o-1\",\"status\":\"pending\",\"dispatch_status\":\"PENDING_DISPATCH\",\"total_amount\":115.00," +
            "\"delivery_fee\":15.00,\"payment_method\":\"cash\",\"payment_status\":\"pending\",\"item_count\":2," +
            "\"items\":[{\"name\":\"شاورما\",\"quantity\":2},{\"name\":\"عصير\",\"quantity\":1}]," +
            "\"recipient_name\":\"عميل\",\"driver_id\":null,\"driver_name\":null,\"ride_id\":null,\"ride_status\":null," +
            "\"created_at\":\"2026-12-12T19:00:00Z\",\"updated_at\":\"2026-12-12T19:00:00Z\"}," +
            "{\"id\":\"o-2\",\"status\":\"ready\",\"dispatch_status\":\"ASSIGNED\",\"total_amount\":200.00," +
            "\"delivery_fee\":15.00,\"payment_method\":\"cash\",\"payment_status\":\"pending\",\"item_count\":1," +
            "\"items\":[{\"name\":\"بيتزا\",\"quantity\":1}],\"recipient_name\":null,\"driver_id\":\"d-1\"," +
            "\"driver_name\":\"كابتن\",\"ride_id\":\"r-1\",\"ride_status\":\"arrived\"," +
            "\"created_at\":\"2026-12-12T18:00:00Z\",\"updated_at\":\"2026-12-12T18:30:00Z\"}]}";

        [Fact]
        public void List_Parses_Server_Orders_And_Pending_Count()
        {
            var r = CashierOrdersList.Parse(ListOk);
            Assert.True(r.Ok);
            Assert.Equal(1, r.PendingCount);
            Assert.Equal(2, r.Orders.Count);
            Assert.Equal("pending", r.Orders[0].Status);
            Assert.Equal(115.00m, r.Orders[0].TotalAmount);
            Assert.Contains("شاورما ×2", r.Orders[0].ItemsSummary);
            Assert.True(r.Orders[0].CanStartPreparing);
            Assert.False(r.Orders[0].CanStartDelivery);
            Assert.False(r.Orders[1].CanStartPreparing);
            Assert.True(r.Orders[1].CanStartDelivery);
        }

        [Fact]
        public void Delivery_Needs_Assigned_Captain_And_Ready_Food()
        {
            var noCaptain = CashierOrdersList.Parse(
                "{\"ok\":true,\"pending_count\":0,\"orders\":[{\"id\":\"o-3\",\"status\":\"ready\",\"total_amount\":50,\"delivery_fee\":15,\"item_count\":0,\"items\":[]}]}");
            Assert.False(noCaptain.Orders[0].CanStartDelivery);
            var stillCooking = CashierOrdersList.Parse(
                "{\"ok\":true,\"pending_count\":0,\"orders\":[{\"id\":\"o-4\",\"status\":\"confirmed\",\"total_amount\":50,\"delivery_fee\":15,\"item_count\":0,\"items\":[],\"driver_id\":\"d-1\",\"ride_status\":\"matched\"}]}");
            Assert.False(stillCooking.Orders[0].CanStartDelivery);
            Assert.True(stillCooking.Orders[0].CanStartPreparing);
        }

        [Fact]
        public void Action_Result_Parses_Ok_Already_And_Refusals()
        {
            var ok = OrderActionResult.Parse("{\"ok\":true,\"code\":\"OK\",\"status\":\"preparing\"}");
            Assert.True(ok.Ok);
            Assert.Equal("preparing", ok.Status);
            Assert.False(ok.Already);
            var again = OrderActionResult.Parse("{\"ok\":true,\"code\":\"OK\",\"already\":true,\"status\":\"preparing\"}");
            Assert.True(again.Already);
            var refused = OrderActionResult.Parse("{\"ok\":false,\"code\":\"TOKEN_USED\"}");
            Assert.False(refused.Ok);
            Assert.Equal("TOKEN_USED", refused.Code);
        }

        [Fact]
        public void Every_Server_Code_Has_A_Readable_Arabic_Message_And_Unknown_Codes_Still_Say_Nothing_Was_Written()
        {
            var codes = new[] { "NOT_FOUND", "INVALID_TRANSITION", "ORDER_NOT_READY", "TOKEN_INVALID",
                "TOKEN_USED", "TOKEN_EXPIRED", "TOKEN_ORDER_MISMATCH", "CAPTAIN_MISMATCH", "CAPTAIN_NOT_OPERATIONAL", "RIDE_NOT_READY", "PRICE_NOT_AGREED", "NOT_ALLOWED" };
            foreach (var c in codes)
            {
                var m = OrderStatusMessages.Arabic(c);
                Assert.False(string.IsNullOrWhiteSpace(m));
                Assert.DoesNotContain(c, m);
                Assert.Matches("[\\u0621-\\u064A]", m);
                Assert.Contains("لم يُسجَّل شيء", m);
            }
            Assert.Contains("لم يُسجَّل شيء", OrderStatusMessages.Arabic("SOMETHING_NEW"));
            Assert.Contains("اتصالاً", OrderStatusMessages.NoConnection);
        }

        [Fact]
        public void Status_Labels_Are_The_Founders_Words()
        {
            Assert.Equal("تم استلام الطلب", OrderStatusMessages.StatusLabel("pending"));
            Assert.Equal("جارى التجهيز", OrderStatusMessages.StatusLabel("preparing"));
            Assert.Equal("خرج للتوصيل", OrderStatusMessages.StatusLabel("delivering"));
        }

        [Fact]
        public async Task Start_Delivery_Posts_The_Scanned_Token_With_The_Device_Tail()
        {
            var handler = new StubHandler().Ok("{\"ok\":true,\"code\":\"OK\",\"status\":\"delivering\"}");
            var client = new SyncClient("https://example.test", "anon", new HttpClient(handler))
            {
                AccessToken = "session",
                DeviceId = "dev-1",
                DeviceSecret = "secret-1",
            };
            var json = await client.StartDelivery("m-1", "o-2", "  abc123  ");
            Assert.True(OrderActionResult.Parse(json).Ok);
            Assert.Single(handler.Requests);
            Assert.EndsWith("/rest/v1/rpc/cashier_start_delivery", handler.Requests[0].Url);
            Assert.Contains("\"p_token\":\"abc123\"", handler.Requests[0].Body);
            Assert.Contains("\"p_device_id\":\"dev-1\"", handler.Requests[0].Body);
            Assert.Contains("\"p_device_secret\":\"secret-1\"", handler.Requests[0].Body);
        }

        [Fact]
        public async Task Orders_List_And_Preparing_Hit_Their_Rpcs()
        {
            var handler = new StubHandler()
                .Ok("{\"ok\":true,\"pending_count\":0,\"orders\":[]}")
                .Ok("{\"ok\":true,\"code\":\"OK\",\"status\":\"preparing\"}");
            var client = new SyncClient("https://example.test", "anon", new HttpClient(handler))
            {
                AccessToken = "session",
                DeviceId = "dev-1",
                DeviceSecret = "secret-1",
            };
            await client.OrdersList("m-1");
            await client.StartPreparing("m-1", "o-1");
            Assert.Equal(2, handler.Requests.Count);
            Assert.EndsWith("/rest/v1/rpc/cashier_orders_list", handler.Requests[0].Url);
            Assert.EndsWith("/rest/v1/rpc/cashier_start_preparing", handler.Requests[1].Url);
            Assert.Contains("\"p_order_id\":\"o-1\"", handler.Requests[1].Body);
        }
    }
}
