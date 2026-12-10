using System.IO;
using System.Net.Http;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class ProductCreatorTests
    {
        [Fact]
        public void Barcode_Canonicalization_Matches_The_Server_Trigger()
        {
            Assert.Null(ProductCreator.CanonicalBarcode("   "));
            Assert.Null(ProductCreator.CanonicalBarcode(null));
            Assert.Equal("622300123", ProductCreator.CanonicalBarcode(" 622300123 \t\r\n"));
        }

        [Fact]
        public async System.Threading.Tasks.Task Create_Posts_And_Caches_The_New_Product()
        {
            var stub = new StubHandler().Ok("[{\"id\":\"p-9\"}]");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1");
            var dbPath = Path.Combine(Path.GetTempPath(), "retail-" + System.Guid.NewGuid() + ".db");
            try
            {
                using (var cache = new RetailCatalogCache(dbPath))
                {
                    var id = await creator.CreateAsync(cache, "Rice 5kg", "ارز ٥ كيلو", 185m, 20, " 6221 ");
                    Assert.Equal("p-9", id);
                    // 452 leaves clients SELECT(id) only: never RETURN *
                    Assert.Contains("products?select=id", stub.Requests[0].Url);
                    Assert.Contains("\"merchant_id\":\"m-1\"", stub.Requests[0].Body);
                    Assert.Contains("\"barcode\":\"6221\"", stub.Requests[0].Body);
                    var cached = cache.ById("p-9");
                    Assert.NotNull(cached);
                    Assert.Equal(185m, cached.Price);
                    Assert.Equal("6221", cached.Barcode);
                }
            }
            finally { Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(dbPath); }
        }

        [Fact]
        public async System.Threading.Tasks.Task An_empty_opening_balance_is_posted_as_null_not_zero()
        {
            // A merchant who has not counted the shelf has not declared "none".
            // null keeps the product untracked and sellable; 0 would refuse the
            // next sale as INSUFFICIENT_STOCK. Omitting the column is no good
            // either, because products.stock_quantity defaults to 0.
            var stub = new StubHandler().Ok("[{\"id\":\"p-1\"}]");
            var creator = new ProductCreator(
                new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub)), "m-1");
            await creator.CreateAsync(null, "Rice", "ارز", 10m, null, null);
            Assert.Contains("\"stock_quantity\":null", stub.Requests[0].Body);
        }

        [Fact]
        public async System.Threading.Tasks.Task A_counted_zero_is_still_posted_as_zero()
        {
            var stub = new StubHandler().Ok("[{\"id\":\"p-1\"}]");
            var creator = new ProductCreator(
                new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub)), "m-1");
            await creator.CreateAsync(null, "Rice", "ارز", 10m, 0, null);
            Assert.Contains("\"stock_quantity\":0", stub.Requests[0].Body);
        }

        [Fact]
        public async System.Threading.Tasks.Task Create_Requires_A_Name()
        {
            var creator = new ProductCreator(new SyncClient("https://x", "k"), "m-1");
            await Assert.ThrowsAsync<System.ArgumentException>(
                () => creator.CreateAsync(null, " ", "", 10m, 0, null));
        }
    }
}
