using System;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text.Json;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The receipt profile is fetched once (669) and cached in the data root, so the
    /// paper prints with no connection. A body this build cannot read must never
    /// replace a good cached copy.
    /// </summary>
    public class ReceiptProfileTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "profile-" + Guid.NewGuid());
        public void Dispose() { try { Directory.Delete(_dir, true); } catch { } }

        private const string Full = "{\"ok\":true,\"store_name\":\"ماركت الشفاء\",\"store_phone\":\"01000000000\"," +
            "\"store_address\":\"ميت غمر\",\"logo_url\":\"https://x/logo.png\",\"owner_name\":\"محمد\"," +
            "\"instapay_qr_path\":\"m-1/instapay-qr.png\",\"device_name\":\"كاشير 1\",\"app_qr_enabled\":false,\"actor_kind\":\"owner\"}";

        [Fact]
        public void Parse_Reads_Every_Field()
        {
            var p = ReceiptProfile.Parse(Full);
            Assert.Equal("ماركت الشفاء", p.StoreName);
            Assert.Equal("01000000000", p.StorePhone);
            Assert.Equal("ميت غمر", p.StoreAddress);
            Assert.Equal("https://x/logo.png", p.LogoUrl);
            Assert.Equal("محمد", p.OwnerName);
            Assert.Equal("m-1/instapay-qr.png", p.InstaPayQrPath);
            Assert.Equal("كاشير 1", p.DeviceName);
            Assert.False(p.AppQrEnabled);
        }

        [Fact]
        public void Parse_Tolerates_Missing_Fields_And_Refuses_A_Refusal()
        {
            var bare = ReceiptProfile.Parse("{\"ok\":true}");
            Assert.NotNull(bare);
            Assert.Null(bare.InstaPayQrPath);
            Assert.False(bare.AppQrEnabled);

            Assert.Null(ReceiptProfile.Parse("{\"ok\":false,\"reason\":\"NOT_ALLOWED\"}"));
            Assert.Null(ReceiptProfile.Parse("not json"));
            Assert.Null(ReceiptProfile.Parse(null));
        }

        [Fact]
        public void Cache_Round_Trips_And_Survives_A_Corrupt_File()
        {
            Assert.Null(ReceiptProfile.Load(_dir));            // nothing cached yet

            var p = ReceiptProfile.Parse(Full);
            Assert.Null(p.Save(_dir));
            var back = ReceiptProfile.Load(_dir);
            Assert.Equal("m-1/instapay-qr.png", back.InstaPayQrPath);
            Assert.Equal("محمد", back.OwnerName);

            File.WriteAllText(ReceiptProfile.PathFor(_dir), "{ broken");
            Assert.Null(ReceiptProfile.Load(_dir));
        }

        [Fact]
        public async Task Profile_Request_Carries_Merchant_And_Device()
        {
            var stub = new StubHandler().Ok(Full);
            var client = new SyncClient("https://x.supabase.co/", "anon", new HttpClient(stub));
            client.DeviceId = "dev-9";
            client.DeviceSecret = "s3cret";

            var body = await client.ReceiptProfile("m-1");
            Assert.Equal(Full, body);
            var req = stub.Requests.Single();
            Assert.Equal("https://x.supabase.co/rest/v1/rpc/cashier_receipt_profile", req.Url);
            using (var doc = JsonDocument.Parse(req.Body))
            {
                Assert.Equal("m-1", doc.RootElement.GetProperty("p_merchant_id").GetString());
                Assert.Equal("dev-9", doc.RootElement.GetProperty("p_device_id").GetString());
            }
        }

        [Fact]
        public async Task Instapay_Qr_Path_Is_Sent_As_A_String_Or_Null()
        {
            var stub = new StubHandler().Ok("{\"ok\":true}").Ok("{\"ok\":true}");
            var client = new SyncClient("https://x.supabase.co/", "anon", new HttpClient(stub));

            await client.SetInstapayQr("m-1", "m-1/instapay-qr.png");
            await client.SetInstapayQr("m-1", null);

            using (var first = JsonDocument.Parse(stub.Requests[0].Body))
                Assert.Equal("m-1/instapay-qr.png", first.RootElement.GetProperty("p_path").GetString());
            using (var second = JsonDocument.Parse(stub.Requests[1].Body))
                Assert.Equal(JsonValueKind.Null, second.RootElement.GetProperty("p_path").ValueKind);
        }

        [Fact]
        public async Task App_Qr_Toggle_Sends_A_Real_Boolean()
        {
            var stub = new StubHandler().Ok("{\"ok\":true,\"app_qr_enabled\":true}");
            var client = new SyncClient("https://x.supabase.co/", "anon", new HttpClient(stub));

            await client.SetReceiptAppQr("m-1", true);
            using (var doc = JsonDocument.Parse(stub.Requests.Single().Body))
            {
                Assert.True(doc.RootElement.GetProperty("p_app_qr_enabled").GetBoolean());
            }
        }
        [Fact]
        public async Task Storage_Download_Sends_The_User_Token_And_Escapes_The_Path()
        {
            var stub = new StubHandler().Ok("PNG");
            var rpc = new SyncClient("https://proj.supabase.co", "anon", new HttpClient(stub));
            rpc.AccessToken = "tok";

            var bytes = await rpc.StorageDownloadAsync("cashier-receipts", "m-1/insta pay.png");

            Assert.Equal(System.Text.Encoding.UTF8.GetBytes("PNG"), bytes);
            Assert.Equal("https://proj.supabase.co/storage/v1/object/authenticated/cashier-receipts/m-1/insta%20pay.png",
                         stub.Requests.Single().Url);
            Assert.Equal("Bearer tok", stub.Authorizations.Single());
        }

        [Fact]
        public async Task Storage_Download_Returns_Null_When_The_Server_Refuses()
        {
            var stub = new StubHandler().Respond(System.Net.HttpStatusCode.NotFound, "{\"error\":\"not_found\"}");
            var rpc = new SyncClient("https://proj.supabase.co", "anon", new HttpClient(stub));
            Assert.Null(await rpc.StorageDownloadAsync("cashier-receipts", "m-1/qr.png"));
        }
}
}
