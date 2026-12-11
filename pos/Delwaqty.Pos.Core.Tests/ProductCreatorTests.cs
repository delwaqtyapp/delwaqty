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
        public async System.Threading.Tasks.Task Create_With_No_Count_Posts_Null_And_Zero_Stays_Zero()
        {
            // An item nobody counted must reach the server as null (untracked: always sellable,
            // never decremented), not as a tracked zero, which the till refuses to sell. The
            // publish path used to invent that zero. A merchant who really counted none still
            // gets a tracked zero, so the two states have to stay distinguishable end to end.
            var stub = new StubHandler().Ok("[{\"id\":\"p-1\"}]").Ok("[{\"id\":\"p-2\"}]");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1");
            var dbPath = Path.Combine(Path.GetTempPath(), "retail-" + System.Guid.NewGuid() + ".db");
            try
            {
                using (var cache = new RetailCatalogCache(dbPath))
                {
                    Assert.Equal("p-1", await creator.CreateAsync(cache, "Rice 5kg", null, 185m, null, null));
                    Assert.Contains("\"stock_quantity\":null", stub.Requests[0].Body);
                    Assert.DoesNotContain("\"stock_quantity\":0", stub.Requests[0].Body);
                    var uncounted = cache.ById("p-1");
                    Assert.NotNull(uncounted);
                    Assert.Null(uncounted.Stock);

                    Assert.Equal("p-2", await creator.CreateAsync(cache, "Salt 1kg", null, 12m, 0, null));
                    Assert.Contains("\"stock_quantity\":0", stub.Requests[1].Body);
                    var counted = cache.ById("p-2");
                    Assert.NotNull(counted);
                    Assert.True(counted.Stock.HasValue && counted.Stock.Value == 0m,
                        "a real count of zero is a tracked zero, not untracked");
                }
            }
            finally { Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(dbPath); }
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
