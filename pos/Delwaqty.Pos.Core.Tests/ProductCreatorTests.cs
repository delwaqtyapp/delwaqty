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
            // The two states are the whole point: null is untracked (always sellable), 0 is a
            // tracked empty shelf the till refuses to sell. A caller that never counted must not
            // be able to reach 0 by leaving the box blank.
            var untracked = new StubHandler().Ok("[{\"id\":\"p-20\"}]");
            var creator = new ProductCreator(
                new SyncClient("https://x.supabase.co", "anon", new HttpClient(untracked)), "m-1");
            var dbPath = Path.Combine(Path.GetTempPath(), "retail-" + System.Guid.NewGuid() + ".db");
            try
            {
                using (var cache = new RetailCatalogCache(dbPath))
                {
                    await creator.CreateAsync(cache, "Installation", "تركيب", 100m, null, null);
                    Assert.Contains("\"stock_quantity\":null", untracked.Requests[0].Body);
                    Assert.DoesNotContain("\"stock_quantity\":0", untracked.Requests[0].Body);
                    Assert.Null(cache.ById("p-20").Stock);
                }
            }
            finally { Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); File.Delete(dbPath); }

            var zero = new StubHandler().Ok("[{\"id\":\"p-21\"}]");
            var zeroCreator = new ProductCreator(
                new SyncClient("https://x.supabase.co", "anon", new HttpClient(zero)), "m-1");
            await zeroCreator.CreateAsync(null, "Empty shelf", "رف فاضي", 10m, 0m, null);
            Assert.Contains("\"stock_quantity\":0", zero.Requests[0].Body);
            Assert.DoesNotContain("\"stock_quantity\":null", zero.Requests[0].Body);
        }

        [Fact]
        public async System.Threading.Tasks.Task Publish_Carries_Every_Field_The_Till_Holds()
        {
            var stub = new StubHandler().Ok("[{\"id\":\"p-10\"}]");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1");
            var product = new RetailProduct
            {
                Id = "local-abc", Name = "Tomato", NameAr = "طماطم", Price = 12.50m, Stock = 40m,
                Barcode = " 6221 ", Category = "خضروات", Unit = "kg", CompareAtPrice = 15m,
                ImageUrl = "https://cdn.example/tomato.jpg", Sku = " TOM-1 ", Available = false,
            };
            var id = await creator.CreateAsync(null, product);
            Assert.Equal("p-10", id);
            var body = stub.Requests[0].Body;
            Assert.Contains("\"unit\":\"kg\"", body);
            // Arabic rides escaped in JSON, so read it back instead of matching raw text.
            using (var doc = System.Text.Json.JsonDocument.Parse(body))
                Assert.Equal("خضروات", doc.RootElement.GetProperty("category").GetString());
            Assert.Contains("\"sku\":\"TOM-1\"", body);
            Assert.Contains("\"compare_at_price\":15", body);
            Assert.Contains("\"image_url\":\"https://cdn.example/tomato.jpg\"", body);
            Assert.Contains("\"stock_quantity\":40", body);
            // An unavailable import must not be forced available on the platform.
            Assert.Contains("\"is_available\":false", body);
        }

        [Fact]
        public async System.Threading.Tasks.Task Publish_Refuses_What_It_Cannot_Carry_Exactly()
        {
            var stub = new StubHandler().Ok("[{\"id\":\"p-11\"}]");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1");
            // A fraction on a unit that counts whole things is still refused: two and a half pieces
            // is not a shelf. Refuse permanently (retrying cannot fix it); the merchant reads Arabic
            // naming the problem and the edit to make.
            var fractional = await Assert.ThrowsAsync<PublishRefusalException>(() => creator.CreateAsync(null,
                new RetailProduct { Name = "Rice", Price = 10m, Stock = 2.5m, Unit = "piece" }));
            Assert.Contains("فيه كسر", fractional.Message);
            Assert.Contains("كيلو أو جرام أو لتر", fractional.Message);
            // A unit this build does not know must not be published as a piece.
            var unit = await Assert.ThrowsAsync<PublishRefusalException>(() => creator.CreateAsync(null,
                new RetailProduct { Name = "Rice", Price = 10m, Stock = 2m, Unit = "crate" }));
            Assert.Contains("مش معروفة للمنصة", unit.Message);
            Assert.Contains("اختار وحدة معروفة", unit.Message);
            Assert.Empty(stub.Requests);
            // And a fraction on a measured unit is published AS ITSELF. This used to be refused for
            // every unit, from the days when stock_quantity was an integer: after 1423 the column
            // carries three decimals, so refusing it here would make the catalogue door disagree
            // with the import about the same shelf - and the cast to int would cut 2.5 kg to 2.
            var measured = await creator.CreateAsync(null,
                new RetailProduct { Name = "Rice", Price = 10m, Stock = 2.5m, Unit = "kg" });
            Assert.Equal("p-11", measured);
            Assert.Contains("\"stock_quantity\":2.5", stub.Requests[0].Body);
        }

        [Fact]
        public async System.Threading.Tasks.Task Publish_Keeps_Untracked_Untracked_And_Drops_A_Device_Picture_Path()
        {
            var stub = new StubHandler().Ok("[{\"id\":\"p-12\"}]");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1");
            await creator.CreateAsync(null, new RetailProduct
            {
                Name = "Tea", Price = 20m, Stock = null,
                ImageUrl = "C:\\Users\\shop\\tea.jpg",
            });
            var body = stub.Requests[0].Body;
            Assert.Contains("\"stock_quantity\":null", body);
            Assert.Contains("\"image_url\":null", body);
        }

        [Theory]
        [InlineData(-3, 10, null, "بقالة", "مخزون الصنف سالب")]            // negative stock
        [InlineData(3000000000, 10, null, "بقالة", "أكبر من اللى المنصة")]  // stock larger than the int column
        [InlineData(3, 10.005, null, "بقالة", "سعر الصنف")]                 // price numeric(10,2) would round
        [InlineData(3, 100000000, null, "بقالة", "سعر الصنف")]              // price larger than numeric(10,2)
        [InlineData(3, -1, null, "بقالة", "سعر الصنف سالب")]                // negative price
        [InlineData(3, 10, -5.0, "بقالة", "سعر قبل الخصم")]                   // negative compare-at
        // Medicine in a shop that is NOT a pharmacy gets the same Arabic ban
        // sentence a pharmacy shop gets, not technical English.
        [InlineData(3, 10, null, "أدوية", "بيع الأدوية لعملاء التطبيق موقوف لحد تسجيل الشركة")]
        [InlineData(3, 10, null, "صيدلية", "موقوف لحد تسجيل الشركة")]
        [InlineData(3, 10, null, "Pharmacy", "موقوف لحد تسجيل الشركة")]
        public async System.Threading.Tasks.Task Publish_Refuses_Negative_Overflow_And_Medicine(
            double stock, double price, double? compareAt, string category, string merchantText)
        {
            var stub = new StubHandler().Ok("[{\"id\":\"p-13\"}]");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1");
            var refusal = await Assert.ThrowsAsync<PublishRefusalException>(() => creator.CreateAsync(null,
                new RetailProduct
                {
                    Name = "Item", Price = (decimal)price, Stock = (decimal)stock,
                    CompareAtPrice = compareAt.HasValue ? (decimal?)compareAt.Value : null,
                    Category = category,
                }));
            Assert.Contains(merchantText, refusal.Message);
            Assert.Empty(stub.Requests);
        }

        [Fact]
        public async System.Threading.Tasks.Task Publish_Refuses_A_Nameless_Item_In_Arabic()
        {
            var creator = new ProductCreator(new SyncClient("https://x", "k"), "m-1");
            var refusal = await Assert.ThrowsAsync<PublishRefusalException>(() => creator.CreateAsync(null,
                new RetailProduct { Name = " ", NameAr = "", Price = 10m, Stock = 1m }));
            Assert.Contains("مالوش اسم", refusal.Message);
        }

        [Fact]
        public void Medicine_Category_Is_Named_And_Grocery_Is_Not()
        {
            Assert.True(ProductCreator.IsMedicineCategory("أدوية"));
            Assert.True(ProductCreator.IsMedicineCategory(" Pharmacy "));
            Assert.False(ProductCreator.IsMedicineCategory("بقالة"));
            Assert.False(ProductCreator.IsMedicineCategory(null));
            Assert.False(ProductCreator.IsMedicineCategory(""));
        }

        [Fact]
        public async System.Threading.Tasks.Task Licensed_Create_Posts_Is_Medicine()
        {
            var stub = new StubHandler().Ok("[{\"id\":\"p-20\"}]");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1")
            {
                PharmacyLicensedProvider = () => true,
            };
            var id = await creator.CreateAsync(null, "Cough syrup", "دواء كحة", 40m, 5, "6222",
                declaredMedicine: true);
            Assert.Equal("p-20", id);
            Assert.Contains("\"is_medicine\":true", stub.Requests[0].Body);
        }

        [Fact]
        public async System.Threading.Tasks.Task Licensed_Publish_Of_A_Medicine_Category_Posts_Is_Medicine()
        {
            var stub = new StubHandler().Ok("[{\"id\":\"p-21\"}]");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1")
            {
                PharmacyLicensedProvider = () => true,
            };
            var id = await creator.CreateAsync(null, new RetailProduct
            {
                Id = "local-9", Name = "Item", NameAr = "صنف عام", Price = 10m, Stock = 3m,
                Category = "صيدلية",
            });
            Assert.Equal("p-21", id);
            Assert.Contains("\"is_medicine\":true", stub.Requests[0].Body);
        }

        [Fact]
        public async System.Threading.Tasks.Task Publish_Refuses_A_Flagged_Medicine_With_A_Plain_Name_And_Category()
        {
            // 1355 defect: isMedicine is computed from the flag too and
            // posted, but the unlicensed refusal checked name and category
            // only. A flagged medicine with a plain name and category
            // (reachable when a licensed publish fails mid-flight and the
            // license is then revoked) was POSTed with is_medicine=true,
            // the server trigger refused it, and the sweep retried it
            // silently on every launch. The flag alone must refuse, as a
            // PublishRefusalException, before any request.
            var stub = new StubHandler().Ok("[{\"id\":\"p-22\"}]");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1"); // no license provider: not licensed
            var refusal = await Assert.ThrowsAsync<PublishRefusalException>(() => creator.CreateAsync(null,
                new RetailProduct
                {
                    Id = "local-22", Name = "Item", NameAr = "صنف عام", Price = 10m, Stock = 3m,
                    Category = "بقالة", IsMedicine = true,
                }));
            Assert.Contains("صنف أدوية", refusal.Message);
            Assert.Contains("موقوف لحد تسجيل الشركة", refusal.Message);
            Assert.Empty(stub.Requests);
        }

        [Fact]
        public async System.Threading.Tasks.Task Licensed_Publish_Of_A_Flagged_Medicine_Posts_Is_Medicine()
        {
            var stub = new StubHandler().Ok("[{\"id\":\"p-23\"}]");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            var creator = new ProductCreator(client, "m-1")
            {
                PharmacyLicensedProvider = () => true,
            };
            var id = await creator.CreateAsync(null, new RetailProduct
            {
                Id = "local-23", Name = "Item", NameAr = "صنف عام", Price = 10m, Stock = 3m,
                Category = "بقالة", IsMedicine = true,
            });
            Assert.Equal("p-23", id);
            Assert.Contains("\"is_medicine\":true", stub.Requests[0].Body);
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
