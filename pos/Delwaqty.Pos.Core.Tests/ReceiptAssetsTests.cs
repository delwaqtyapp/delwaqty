using System;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The shop's pictures are cached on disk so the till shows the InstaPay QR and
    /// prints the logo with no connection. A failed refresh must never wipe the copy
    /// the shop already has, and a merchant-editable URL must never make the till call
    /// anywhere but the platform. No test here touches the network.
    /// </summary>
    public class ReceiptAssetsTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "assets-" + Guid.NewGuid());

        public ReceiptAssetsTests() { Directory.CreateDirectory(_dir); }
        public void Dispose() { try { Directory.Delete(_dir, true); } catch { } }

        private sealed class StubHandler : HttpMessageHandler
        {
            private readonly byte[] _bytes;
            private readonly HttpStatusCode _status;
            public int Calls;
            public string LastUrl;
            public string LastAuthorization;
            public StubHandler(byte[] bytes, HttpStatusCode status = HttpStatusCode.OK)
            { _bytes = bytes; _status = status; }
            protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
            {
                Calls++;
                LastUrl = request.RequestUri == null ? null : request.RequestUri.AbsoluteUri;
                LastAuthorization = request.Headers.Authorization == null
                    ? null : request.Headers.Authorization.ToString();
                var res = new HttpResponseMessage(_status);
                if (_bytes != null) res.Content = new ByteArrayContent(_bytes);
                return Task.FromResult(res);
            }
        }

        [Fact]
        public async Task Logo_Is_Cached_And_Loaded_Back()
        {
            var logo = new byte[] { 137, 80, 78, 71, 1, 2, 3 };
            var handler = new StubHandler(logo);
            var profile = new ReceiptProfile { StoreName = "محل", LogoUrl = "https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/logo.png" };

            await ReceiptAssets.RefreshAsync(
                new SyncClient("https://bttnlkmwhorjamzemwda.supabase.co", "anon", new HttpClient(handler)),
                _dir, profile, new HttpClient(handler));

            Assert.Equal(1, handler.Calls);
            Assert.Equal(logo, ReceiptAssets.Load(ReceiptAssets.LogoPath(_dir)));
        }

        [Fact]
        public async Task A_Failed_Refresh_Keeps_The_Cached_Logo()
        {
            var good = new byte[] { 1, 2, 3 };
            var url = "https://bttnlkmwhorjamzemwda.supabase.co/logo.png";
            var platform = "https://bttnlkmwhorjamzemwda.supabase.co";
            await ReceiptAssets.RefreshAsync(
                new SyncClient(platform, "anon", new HttpClient(new StubHandler(good))), _dir,
                new ReceiptProfile { LogoUrl = url }, new HttpClient(new StubHandler(good)));

            await ReceiptAssets.RefreshAsync(
                new SyncClient(platform, "anon", new HttpClient(new StubHandler(null, HttpStatusCode.InternalServerError))),
                _dir, new ReceiptProfile { LogoUrl = url },
                new HttpClient(new StubHandler(null, HttpStatusCode.InternalServerError)));

            Assert.Equal(good, ReceiptAssets.Load(ReceiptAssets.LogoPath(_dir)));
        }

        [Fact]
        public async Task A_Logo_Off_The_Platform_Is_Never_Fetched()
        {
            var handler = new StubHandler(new byte[] { 9 });
            var platform = "https://bttnlkmwhorjamzemwda.supabase.co";

            // Another host, plain http, and a lookalike suffix are all refused before any call.
            foreach (var url in new[]
            {
                "https://evil.example/logo.png",
                "http://bttnlkmwhorjamzemwda.supabase.co/logo.png",
                "https://bttnlkmwhorjamzemwda.supabase.co.evil.example/logo.png",
            })
            {
                await ReceiptAssets.RefreshAsync(
                    new SyncClient(platform, "anon", new HttpClient(handler)), _dir,
                    new ReceiptProfile { LogoUrl = url }, new HttpClient(handler));
                Assert.False(ReceiptAssets.IsPlatformHttpsUrl(url, platform), url);
            }
            Assert.Equal(0, handler.Calls);
            Assert.False(File.Exists(ReceiptAssets.LogoPath(_dir)));
        }

        [Fact]
        public void IsPlatformHttpsUrl_Accepts_The_Projects_Own_Https_Host()
        {
            var platform = "https://bttnlkmwhorjamzemwda.supabase.co";
            Assert.True(ReceiptAssets.IsPlatformHttpsUrl(platform + "/a/b.png", platform));
            Assert.True(ReceiptAssets.IsPlatformHttpsUrl("https://cdn.bttnlkmwhorjamzemwda.supabase.co/a.png", platform));
            Assert.False(ReceiptAssets.IsPlatformHttpsUrl("", platform));
            Assert.False(ReceiptAssets.IsPlatformHttpsUrl(null, platform));
        }

        [Fact]
        public async Task No_Profile_Writes_Nothing_And_Missing_Files_Load_As_Null()
        {
            await ReceiptAssets.RefreshAsync(null, _dir, null);
            Assert.False(File.Exists(ReceiptAssets.QrPath(_dir)));
            Assert.Null(ReceiptAssets.Load(ReceiptAssets.QrPath(_dir)));
        }
    }
}
