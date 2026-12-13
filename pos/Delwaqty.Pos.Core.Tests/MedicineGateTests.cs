using System;
using System.Collections.Generic;
using System.IO;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>A medicine must not be created or sold as a generic item.
    /// Since the 2026-12-12 owner decision a pharmacy with an approved
    /// license proof may sell it as medicine (1355); every other shop, and
    /// every stale or revoked proof, refuses exactly as before.</summary>
    public class MedicineGateTests
    {
        [Theory]
        [InlineData("دواء كحة")]
        [InlineData("روشتة شهرية")]
        [InlineData("مضاد حيوي 500")]
        [InlineData("Prescription refill")]
        [InlineData("PHARMACY item")]
        public void Medicine_Names_Are_Refused(string name)
        {
            Assert.True(MedicineGate.NameDeclaresMedicine(name));
            var sale = new SaleBuilder();
            Assert.Throws<MedicineSaleRefusedException>(() => sale.AddLine(
                new SaleLine { Name = name, Qty = 1, UnitPrice = 10m }));
            Assert.Empty(sale.Lines);
        }

        // The spellings a cashier actually types: hamza dropped, ة typed ه,
        // ى typed for ي, the colloquial دوا/برشام. None may walk past.
        [Theory]
        [InlineData("ادوية")]
        [InlineData("أدويه")]
        [InlineData("روشته شهرية")]
        [InlineData("صيدليه النور")]
        [InlineData("مضاد حيوى 500")]
        [InlineData("دوا كحة")]
        [InlineData("الدوا")]
        [InlineData("برشام صداع")]
        [InlineData("دَواء كحة")]
        public void Typed_Spelling_Variants_Are_Refused(string name)
        {
            Assert.True(MedicineGate.NameDeclaresMedicine(name));
            var sale = new SaleBuilder();
            Assert.Throws<MedicineSaleRefusedException>(() => sale.AddLine(
                new SaleLine { Name = name, Qty = 1, UnitPrice = 10m }));
            Assert.Empty(sale.Lines);
        }

        // Brand names declare a medicine as plainly as the word دواء:
        // without the brand layer these sold, were created, published and
        // imported as generic grocery.
        [Theory]
        [InlineData("Panadol Extra 500")]
        [InlineData("Panadol500")]
        [InlineData("بنادول اكسترا")]
        [InlineData("بانادول أدفانس")]
        [InlineData("Augmentin 1g")]
        [InlineData("أوجمنتين")]
        [InlineData("Voltaren 50")]
        [InlineData("فولتارين")]
        [InlineData("Concor 5")]
        [InlineData("كونكور")]
        [InlineData("Cataflam")]
        [InlineData("Paracetamol 500mg")]
        public void Brand_Medicine_Names_Are_Refused(string name)
        {
            Assert.True(MedicineGate.NameDeclaresMedicine(name));
            var sale = new SaleBuilder();
            Assert.Throws<MedicineSaleRefusedException>(() => sale.AddLine(
                new SaleLine { Name = name, Qty = 1, UnitPrice = 10m }));
            Assert.Empty(sale.Lines);
        }

        [Theory]
        [InlineData("عصير برتقال")]
        [InlineData("شراب توت")]
        [InlineData("بذور دوار الشمس")]
        [InlineData("Rice 5kg")]
        [InlineData("شاي ليبتون")]
        [InlineData("قهوة نسكافيه")]
        [InlineData("سكر ابيض 1kg")]
        public void Grocery_Names_Still_Sell(string name)
        {
            Assert.False(MedicineGate.NameDeclaresMedicine(name));
            var sale = new SaleBuilder();
            sale.AddLine(new SaleLine { Name = name, Qty = 1, UnitPrice = 10m });
            Assert.Single(sale.Lines);
        }

        [Fact]
        public void Declared_Medicine_Line_Is_Refused_Even_With_A_Plain_Name()
        {
            var sale = new SaleBuilder();
            Assert.Throws<MedicineSaleRefusedException>(() => sale.AddLine(
                new SaleLine
                {
                    Name = "صنف",
                    Qty = 1,
                    UnitPrice = 10m,
                    DeclaredMedicine = true,
                }));
            Assert.Empty(sale.Lines);
        }

        [Fact]
        public async System.Threading.Tasks.Task Declared_Medicine_Product_Is_Not_Created()
        {
            var creator = new ProductCreator(new SyncClient("https://x", "k"), "m-1");
            await Assert.ThrowsAsync<MedicineSaleRefusedException>(
                () => creator.CreateAsync(null, "Item", "صنف", 10m, 0, null,
                    declaredMedicine: true));
            await Assert.ThrowsAsync<MedicineSaleRefusedException>(
                () => creator.CreateAsync(null, "دواء", "", 10m, 0, null));
        }

        // An imported/local item named as medicine under a generic category
        // must not publish to the customer app. The refusal type is the
        // contract: PublishRefusalException is final and named in the sweep;
        // any other exception is retryable and retried silently each launch.
        [Theory]
        [InlineData("دواء كحة", null, "عام")]
        [InlineData("Cough item", "دوا كحة", "")]
        [InlineData("ادوية", null, null)]
        public async System.Threading.Tasks.Task Medicine_Named_Product_Is_Not_Published(
            string name, string nameAr, string category)
        {
            var creator = new ProductCreator(new SyncClient("https://x", "k"), "m-1");
            var ex = await Assert.ThrowsAsync<PublishRefusalException>(
                () => creator.CreateAsync(null, new RetailProduct
                {
                    Id = "local-1",
                    Name = name,
                    NameAr = nameAr,
                    Category = category,
                    Price = 10m,
                }));
            Assert.Contains("أدوية", ex.Message);
            Assert.Contains("مش هيتنشر", ex.Message);
            // AddLine refuses a medicine-named line too, so the publish
            // refusal must say it will not sell from the cashier under
            // this name either — never that it still works there as-is.
            Assert.Contains("مش هيتباع من الكاشير بالاسم ده كمان", ex.Message);
            Assert.Contains("لو الاسم غلط عدّله", ex.Message);
            Assert.DoesNotContain("شغال على الكاشير", ex.Message);
        }

        // Category-only refusal (plain name): since 1355 the till refuses
        // it too — the search row carries the category as the line's
        // medicine declaration — so the sentence must say it will not sell
        // at the cashier either until a license proof is approved.
        [Fact]
        public async System.Threading.Tasks.Task Medicine_Category_Only_Product_Keeps_Cashier_Sentence()
        {
            var creator = new ProductCreator(new SyncClient("https://x", "k"), "m-1");
            var ex = await Assert.ThrowsAsync<PublishRefusalException>(
                () => creator.CreateAsync(null, new RetailProduct
                {
                    Id = "local-2",
                    Name = "صنف عام",
                    Category = "صيدلية",
                    Price = 10m,
                }));
            Assert.Contains("تصنيفه", ex.Message);
            Assert.Contains("مش هيتباع من الكاشير كمان", ex.Message);
            Assert.Contains("إثبات ترخيص صيدلية معتمد", ex.Message);
            Assert.DoesNotContain("شغال على الكاشير", ex.Message);
        }

        [Fact]
        public void Licensed_Pharmacy_May_Ring_Declared_And_Named_Medicine()
        {
            var sale = new SaleBuilder { PharmacyLicensedProvider = () => true };
            sale.AddLine(new SaleLine
            {
                Name = "صنف", Qty = 1, UnitPrice = 10m, DeclaredMedicine = true,
            });
            sale.AddLine(new SaleLine { Name = "دواء كحة", Qty = 1, UnitPrice = 25m });
            sale.Close();
            Assert.Equal(2, sale.Lines.Count);
        }

        [Fact]
        public void License_Lost_Between_Add_And_Close_Refuses_At_Close()
        {
            var licensed = true;
            var sale = new SaleBuilder { PharmacyLicensedProvider = () => licensed };
            sale.AddLine(new SaleLine
            {
                Name = "صنف", Qty = 1, UnitPrice = 10m, DeclaredMedicine = true,
            });
            licensed = false;
            Assert.Throws<MedicineSaleRefusedException>(() => sale.Close());
        }

        [Fact]
        public void A_Throwing_License_Provider_Fails_Closed()
        {
            var sale = new SaleBuilder
            {
                PharmacyLicensedProvider = () => { throw new InvalidOperationException("db gone"); },
            };
            Assert.Throws<MedicineSaleRefusedException>(() => sale.AddLine(
                new SaleLine
                {
                    Name = "صنف", Qty = 1, UnitPrice = 10m, DeclaredMedicine = true,
                }));
            Assert.Empty(sale.Lines);
        }

        [Fact]
        public void The_Licensed_Gate_Overload_Refuses_Only_Without_The_License()
        {
            MedicineGate.RefuseIfMedicine(true, true, "دواء كحة");
            Assert.Throws<MedicineSaleRefusedException>(
                () => MedicineGate.RefuseIfMedicine(true, false, "صنف"));
            Assert.Throws<MedicineSaleRefusedException>(
                () => MedicineGate.RefuseIfMedicine(false, false, "دواء كحة"));
        }

        [Fact]
        public async System.Threading.Tasks.Task Publish_Sweep_Reports_Medicine_By_Name_As_Final_Not_Retry()
        {
            var dir = Path.Combine(Path.GetTempPath(),
                "medgate-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            try
            {
                using (var cache = new RetailCatalogCache(Path.Combine(dir, "products.db")))
                {
                    var creator = new ProductCreator(new SyncClient("https://x", "k"), "m-1");
                    var products = new List<RetailProduct>
                    {
                        new RetailProduct
                        {
                            Id = "local-1",
                            Name = "دواء كحة",
                            Category = "عام",
                            Price = 10m,
                        },
                    };
                    var report = await LocalDataAdoption.PublishProductsWithReportAsync(
                        cache, products, p => creator.CreateAsync(cache, p));
                    Assert.Equal(0, report.Published);
                    Assert.Single(report.Failures);
                    // Final, named, in Arabic — never the retryable bucket.
                    Assert.True(report.Failures[0].NeedsItemFix);
                    Assert.Equal(1, report.NeedsItemFixCount);
                    Assert.Equal(0, report.RetryableCount);
                    Assert.Equal("دواء كحة", report.Failures[0].ItemName);
                    Assert.Contains("مش هيتنشر", report.Failures[0].Reason);
                    var message = report.MerchantMessage();
                    Assert.Contains("دواء كحة", message);
                    Assert.Contains("مش هيتنشر لوحده", message);
                    Assert.DoesNotContain("هيتحاول نشره تانى مع التشغيل الجاى", message);
                }
            }
            finally
            {
                try { Directory.Delete(dir, true); } catch { }
            }
        }
    }
}
