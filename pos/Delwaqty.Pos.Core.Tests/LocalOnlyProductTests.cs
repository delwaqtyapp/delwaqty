using System;
using System.IO;
using System.Net.Http;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// A standalone buyer (account with a subscription, no shop) sells on this
    /// device only: creating an item must never touch the network.
    /// </summary>
    public sealed class LocalOnlyProductTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "localonly-" + Guid.NewGuid().ToString("N"));

        [Fact]
        public async Task A_standalone_buyer_creates_an_item_without_the_network()
        {
            Directory.CreateDirectory(_dir);
            var handler = new StubHandler();
            var rpc = new SyncClient("https://demo.supabase.co", "anon-key", new HttpClient(handler));
            var cache = new RetailCatalogCache(Path.Combine(_dir, "products.db"));
            var creator = new ProductCreator(rpc, "local-user-1", true);

            var id = await creator.CreateAsync(cache, "Rice 1kg", "أرز ١ كجم", 45m, 12, "6221000001");

            Assert.StartsWith("local-", id);
            Assert.Empty(handler.Requests);
            var saved = cache.ById(id);
            Assert.NotNull(saved);
            Assert.Equal(45m, saved.Price);
        }

        [Fact]
        public async Task A_merchant_still_creates_the_item_on_the_server()
        {
            Directory.CreateDirectory(_dir);
            var handler = new StubHandler().Ok("[{\"id\":\"srv-1\"}]");
            var rpc = new SyncClient("https://demo.supabase.co", "anon-key", new HttpClient(handler));
            var cache = new RetailCatalogCache(Path.Combine(_dir, "products.db"));
            var creator = new ProductCreator(rpc, "11111111-1111-1111-1111-111111111111");

            var id = await creator.CreateAsync(cache, "Rice 1kg", "أرز ١ كجم", 45m, 12, "6221000001");

            Assert.Equal("srv-1", id);
            Assert.Single(handler.Requests);
            Assert.Contains("products?select=id", handler.Requests[0].Url);
        }

        public void Dispose()
        {
            try { if (Directory.Exists(_dir)) Directory.Delete(_dir, true); } catch { }
        }
    }
}
