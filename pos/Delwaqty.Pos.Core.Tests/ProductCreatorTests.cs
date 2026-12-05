using System;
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
        public async System.Threading.Tasks.Task An_Item_Created_With_No_Connection_Is_Saved_On_The_Device()
        {
            var stub = new StubHandler().Fail(new HttpRequestException("no such host"));
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1");
            var dbPath = Path.Combine(Path.GetTempPath(), "retail-" + System.Guid.NewGuid() + ".db");
            try
            {
                using (var cache = new RetailCatalogCache(dbPath))
                {
                    var id = await creator.CreateAsync(cache, "Rice 5kg", "ارز", 20m, 5, " 6222 ");
                    Assert.True(ProductCreator.IsLocalId(id));
                    var saved = cache.ById(id);
                    Assert.NotNull(saved);
                    Assert.Equal(20m, saved.Price);
                    Assert.Equal("6222", saved.Barcode);
                    // The publish sweep looks for exactly this: one row still local.
                    Assert.Single(LocalDataAdoption.UnpublishedProducts(cache));
                }
            }
            finally { Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(dbPath); }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Server_Refusal_Is_Never_Disguised_As_An_Offline_Item()
        {
            // 452 keeps products writable by the owner only: a staff account gets this,
            // and it must reach the cashier as a refusal, not as a queued local item.
            var stub = new StubHandler().Respond(System.Net.HttpStatusCode.Forbidden,
                "{\"code\":\"42501\",\"message\":\"new row violates row-level security policy\"}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1");
            var dbPath = Path.Combine(Path.GetTempPath(), "retail-" + System.Guid.NewGuid() + ".db");
            try
            {
                using (var cache = new RetailCatalogCache(dbPath))
                {
                    var ex = await Assert.ThrowsAsync<InvalidOperationException>(
                        () => creator.CreateAsync(cache, "Rice", "ارز", 20m, 5, "6223"));
                    Assert.Contains("403", ex.Message);
                    Assert.Equal(0, cache.Count());
                }
            }
            finally { Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(dbPath); }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Duplicate_Barcode_Is_Refused_Offline_Too()
        {
            var stub = new StubHandler()
                .Fail(new HttpRequestException("offline"))
                .Fail(new HttpRequestException("offline"));
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1");
            var dbPath = Path.Combine(Path.GetTempPath(), "retail-" + System.Guid.NewGuid() + ".db");
            try
            {
                using (var cache = new RetailCatalogCache(dbPath))
                {
                    await creator.CreateAsync(cache, "Rice", "ارز", 20m, 5, "6224");
                    await Assert.ThrowsAsync<InvalidOperationException>(
                        () => creator.CreateAsync(cache, "Rice again", "ارز تاني", 25m, 5, "6224"));
                    Assert.Equal(1, cache.Count());
                }
            }
            finally { Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(dbPath); }
        }

        [Fact]
        public async System.Threading.Tasks.Task The_Barcode_Lookup_Goes_Through_The_Definer_Rpc()
        {
            // 836: the PostgREST read cannot filter on merchant_id or barcode.
            // `authenticated` holds column SELECT on products.id only, and a WHERE
            // needs column privilege on every column it names, so the old query was
            // refused with 42501 and a barcoded item never published. This pins the
            // transport: the lookup must be the definer function, not a table read.
            var stub = new StubHandler().Ok("\"p-9\"");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1");
            var id = await creator.FindByBarcodeAsync(" 6221 ");
            Assert.Equal("p-9", id);
            Assert.Contains("/rest/v1/rpc/cashier_find_product_by_barcode", stub.Requests[0].Url);
            Assert.Contains("\"p_merchant_id\":\"m-1\"", stub.Requests[0].Body);
            Assert.Contains("\"p_barcode\":\"6221\"", stub.Requests[0].Body);
        }

        [Fact]
        public async System.Threading.Tasks.Task An_Absent_Barcode_Is_Not_A_Failure()
        {
            var stub = new StubHandler().Ok("null");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1");
            Assert.Null(await creator.FindByBarcodeAsync("6221"));
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Refused_Lookup_Throws_And_Is_Never_Read_As_Absent()
        {
            // The function answers a refusal with the generic 42501. If the sweep
            // read that as "no such product" it would create a second item, and if
            // it read a transport failure as "absent" it would do the same. Both
            // must throw so the item stays local and the next tick asks again.
            // Two stubs, because StubHandler serves a queued throw before a queued
            // response: one handler cannot express "answer 403 first, then go dead".
            var refusal = new StubHandler()
                .Respond(System.Net.HttpStatusCode.Forbidden, "{\"code\":\"42501\",\"message\":\"not authorized\"}");
            var refusedClient = new SyncClient("https://x.supabase.co", "anon", new HttpClient(refusal));
            var refused = await Assert.ThrowsAsync<RpcException>(
                () => new ProductCreator(refusedClient, "m-1").FindByBarcodeAsync("6221"));
            Assert.Equal(403, refused.StatusCode);

            var dead = new StubHandler().Fail(new HttpRequestException("offline"));
            var deadClient = new SyncClient("https://x.supabase.co", "anon", new HttpClient(dead));
            await Assert.ThrowsAsync<HttpRequestException>(
                () => new ProductCreator(deadClient, "m-1").FindByBarcodeAsync("6221"));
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
