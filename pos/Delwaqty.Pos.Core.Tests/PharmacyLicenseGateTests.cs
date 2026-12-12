using System;
using System.Collections.Generic;
using System.IO;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Import;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The cashier half of the pharmacy licence gate (founder 2026-12-12:
    /// licensed pharmacy only, with licence proof approved). Cases C-01…
    /// C-15 of TEST-AND-GATE-PLAN-2026-12-12 §3/§4/§6. The clock is pinned
    /// (R12): every context runs on Now0, so the 24-hour offline window is
    /// exercised by moving VerifiedAtUtc, never by waiting.
    /// </summary>
    public class PharmacyLicenseGateTests
    {
        private static readonly DateTimeOffset Now0 =
            new DateTimeOffset(2026, 12, 12, 12, 0, 0, TimeSpan.Zero);

        private static PharmacyLicenseContext Ctx(string status,
            string merchantType = "pharmacy",
            DateTimeOffset? expiresAt = null,
            DateTimeOffset? verifiedAt = null)
        {
            return new PharmacyLicenseContext
            {
                MerchantType = merchantType,
                Status = status,
                ExpiresAt = expiresAt,
                VerifiedAtUtc = verifiedAt ?? Now0,
                Clock = () => Now0,
            };
        }

        private static PharmacyLicenseContext Approved()
        {
            return Ctx("approved");
        }

        private static SaleBuilder Sale(PharmacyLicenseContext license)
        {
            return new SaleBuilder { LicenseContext = license };
        }

        private static SaleLine MedicineLine()
        {
            return new SaleLine { Name = "دواء كحة", Qty = 1, UnitPrice = 10m };
        }

        private static SaleLine GroceryLine(string name = "عصير برتقال")
        {
            return new SaleLine { Name = name, Qty = 1, UnitPrice = 10m };
        }

        // ---- C-01: no licence proof refuses, cart untouched ----

        [Fact]
        public void C01_NoLicense_AddLine_Medicine_Refused()
        {
            var sale = Sale(Ctx("none"));
            var ex = Assert.Throws<MedicineSaleRefusedException>(() => sale.AddLine(MedicineLine()));
            Assert.Equal(PharmacyLicenseContext.CodeRequired, ex.Code);
            Assert.Empty(sale.Lines);

            // No stamp at all (null context, pre-gate seal) fails closed too.
            var unstamped = new SaleBuilder();
            Assert.Throws<MedicineSaleRefusedException>(() => unstamped.AddLine(MedicineLine()));
            Assert.Empty(unstamped.Lines);
        }

        // ---- C-02: proof submitted, awaiting decision ----

        [Theory]
        [InlineData("pending")]
        [InlineData("submitted")]
        public void C02_Pending_AddLine_Medicine_Refused(string status)
        {
            var sale = Sale(Ctx(status));
            var ex = Assert.Throws<MedicineSaleRefusedException>(() => sale.AddLine(MedicineLine()));
            Assert.Equal(PharmacyLicenseContext.CodePending, ex.Code);
            Assert.Contains("قيد المراجعة", ex.Message);
            Assert.Empty(sale.Lines);
        }

        // ---- C-03: approved sells ----

        [Fact]
        public void C03_Approved_AddLine_Medicine_Sells()
        {
            var sale = Sale(Approved());
            sale.AddLine(MedicineLine());
            sale.AddLine(GroceryLine());
            sale.Close();
            Assert.Equal(2, sale.Lines.Count);
            Assert.Single(sale.Payments);
            Assert.Equal(20m, sale.Payments[0].Amount);
        }

        // ---- C-04: revoke between AddLine and Close blocks at Close ----

        [Fact]
        public void C04_RevokedBetweenAddAndClose_RefusedAtClose()
        {
            var license = Approved();
            var sale = Sale(license);
            sale.AddLine(MedicineLine());
            sale.AddLine(GroceryLine());

            // The revoke lands (sync refresh) while the cart is open.
            license.ApplyStamp("pharmacy", "revoked", null, Now0);

            var ex = Assert.Throws<MedicineSaleRefusedException>(() => sale.Close());
            Assert.Equal(PharmacyLicenseContext.CodeRevoked, ex.Code);
            // Refusal before any payment mutation; the cart is intact.
            Assert.Empty(sale.Payments);
            Assert.Equal(2, sale.Lines.Count);

            // The pay-time check names exactly the blocked lines.
            var blocked = MedicineCartCheck.BlockedLines(sale.Lines, license);
            Assert.Single(blocked);
            Assert.Equal("دواء كحة", blocked[0].Name);
            Assert.Contains("دواء كحة", MedicineCartCheck.RefusalMessage(blocked, license));

            // Take the medicine off: the rest of the cart completes.
            sale.RemoveLineAt(0);
            sale.Close();
            Assert.Single(sale.Payments);
            Assert.Equal(10m, sale.Payments[0].Amount);
        }

        [Fact]
        public void C04b_DeclaredAfterAddLine_RefusedAtClose_WithoutLicense()
        {
            // #1898's mutation hole, licence-aware: a line declared (or
            // renamed) into a medicine after AddLine is judged at Close.
            var sale = new SaleBuilder();
            var line = new SaleLine { Name = "صنف", Qty = 1, UnitPrice = 10m };
            sale.AddLine(line);
            line.DeclaredMedicine = true;
            Assert.Throws<MedicineSaleRefusedException>(() => sale.Close());
            Assert.Empty(sale.Payments);

            var sale2 = new SaleBuilder();
            var line2 = new SaleLine { Name = "صنف", Qty = 1, UnitPrice = 10m };
            sale2.AddLine(line2);
            line2.Name = "دواء كحة";
            Assert.Throws<MedicineSaleRefusedException>(() => sale2.Close());
            Assert.Empty(sale2.Payments);
        }

        // ---- C-05: grocery sells in every licence state ----

        [Theory]
        [InlineData("none")]
        [InlineData("pending")]
        [InlineData("approved")]
        [InlineData("revoked")]
        [InlineData("rejected")]
        public void C05_Grocery_Sells_In_Every_License_State(string status)
        {
            foreach (var name in new[] { "عصير برتقال", "شراب توت", "بذور دوار الشمس", "Rice 5kg" })
            {
                var sale = Sale(Ctx(status));
                sale.AddLine(GroceryLine(name));
                sale.Close();
                Assert.Single(sale.Payments);
            }
        }

        // ---- C-06: spelling variants follow the licence ----

        [Theory]
        [InlineData("ادوية")]
        [InlineData("روشته شهرية")]
        [InlineData("صيدليه النور")]
        [InlineData("مضاد حيوى 500")]
        [InlineData("دوا كحة")]
        [InlineData("برشام صداع")]
        [InlineData("دَواء كحة")]
        public void C06_Spelling_Variants_Refused_When_Not_Approved(string name)
        {
            var refused = Sale(Ctx("none"));
            Assert.Throws<MedicineSaleRefusedException>(() => refused.AddLine(
                new SaleLine { Name = name, Qty = 1, UnitPrice = 10m }));
            Assert.Empty(refused.Lines);

            // The same names sell for the licensed pharmacy: the name
            // definition identifies medicine, it does not ban the word.
            var allowed = Sale(Approved());
            allowed.AddLine(new SaleLine { Name = name, Qty = 1, UnitPrice = 10m });
            Assert.Single(allowed.Lines);
        }

        // ---- C-07: declared medicine with a plain name ----

        [Fact]
        public void C07_DeclaredMedicine_PlainName_Follows_License()
        {
            foreach (var status in new[] { "none", "pending", "revoked", "rejected" })
            {
                var sale = Sale(Ctx(status));
                Assert.Throws<MedicineSaleRefusedException>(() => sale.AddLine(
                    new SaleLine { Name = "صنف", Qty = 1, UnitPrice = 10m, DeclaredMedicine = true }));
                Assert.Empty(sale.Lines);
            }
            var approved = Sale(Approved());
            approved.AddLine(new SaleLine { Name = "صنف", Qty = 1, UnitPrice = 10m, DeclaredMedicine = true });
            approved.Close();
            Assert.Single(approved.Payments);
        }

        // ---- C-08: product creation follows the licence ----

        [Fact]
        public async Task C08_CreateProduct_Medicine_Follows_License()
        {
            var refused = new ProductCreator(new SyncClient("https://x", "k"), "m-1",
                localOnly: true, license: Ctx("none"));
            var ex = await Assert.ThrowsAsync<MedicineSaleRefusedException>(
                () => refused.CreateAsync(null, "Item", "صنف", 10m, 0, null, declaredMedicine: true));
            Assert.Equal(PharmacyLicenseContext.CodeRequired, ex.Code);
            await Assert.ThrowsAsync<MedicineSaleRefusedException>(
                () => refused.CreateAsync(null, "دواء", "", 10m, 0, null));

            var dir = Path.Combine(Path.GetTempPath(), "pharmgate-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            try
            {
                using (var cache = new RetailCatalogCache(Path.Combine(dir, "products.db")))
                {
                    var creator = new ProductCreator(new SyncClient("https://x", "k"), "m-1",
                        localOnly: true, license: Approved());
                    var id = await creator.CreateAsync(cache, "Item", "صنف", 10m, 0, null,
                        declaredMedicine: true);
                    var stored = cache.ById(id);
                    Assert.NotNull(stored);
                    // Created as declared medicine, never as a generic item.
                    Assert.True(stored.IsMedicine);
                    Assert.True(MedicineGate.IsMedicineProduct(stored));
                }
            }
            finally
            {
                try { Directory.Delete(dir, true); } catch { }
            }
        }

        // ---- C-09: import follows the licence ----

        private const string ImportHeader =
            "item_id,barcode,name_ar,name_en,category,unit,price,compare_at_price,stock,image,image_url,sku,available";

        private static string ImportFile(params string[] rows)
        {
            return ImportHeader + "\r\n" + string.Join("\r\n", rows) + "\r\n";
        }

        [Fact]
        public void C09_Import_MedicineRows_Follow_License()
        {
            var text = ImportFile(
                ",,دواء كحة,,عام,piece,25.00,,10,,,,",
                ",,صنف عام,,صيدلية,piece,30.00,,5,,,,",
                ",,عصير برتقال,,مشروبات,piece,15.00,,7,,,,");

            var refused = CatalogImportRunner.Preview(text, null,
                new ImportOptions { License = Ctx("none") });
            Assert.Equal(2, refused.RejectedCount);
            Assert.Equal(1, refused.NewCount);
            Assert.Contains("ترخيص", refused.Rows[0].Reason);
            Assert.Contains("ترخيص", refused.Rows[1].Reason);
            Assert.False(refused.MedicineAllowed);

            var approved = CatalogImportRunner.Preview(text, null,
                new ImportOptions { License = Approved() });
            Assert.Equal(0, approved.RejectedCount);
            Assert.Equal(3, approved.NewCount);
            Assert.True(approved.MedicineAllowed);
            Assert.True(approved.Rows[0].IsMedicine);
            Assert.True(approved.Rows[1].IsMedicine);
            Assert.False(approved.Rows[2].IsMedicine);
        }

        [Fact]
        public void C09b_Import_PharmacyColumns_LandAsMedicine_WithWarning_WhenApproved()
        {
            var text = "barcode,name_ar,price,scientific_name,form,concentration,pack_size,prescription\r\n"
                + "6221031234599,بنادول 500,25.00,Paracetamol,أقراص,500mg,20,1\r\n";

            var approved = CatalogImportRunner.Preview(text, null,
                new ImportOptions { License = Approved() });
            Assert.Equal(1, approved.NewCount);
            Assert.Equal(0, approved.RejectedCount);
            Assert.True(approved.Rows[0].IsMedicine);
            // The columns have no storage yet: named in a warning, not dropped silently.
            Assert.Equal(1, approved.WarningCount);
            Assert.Contains("scientific_name", approved.Rows[0].Warning);

            var refused = CatalogImportRunner.Preview(text, null,
                new ImportOptions { License = Ctx("revoked") });
            Assert.Equal(0, refused.NewCount);
            Assert.Equal(1, refused.RejectedCount);
            Assert.Contains("اتلغى", refused.Rows[0].Reason);
        }

        // ---- C-10: an offline medicine sale refused on sync is final ----

        [Fact]
        public void C10_Offline_QueuedSale_RejectedOnSync_AfterRevoke()
        {
            foreach (var code in new[]
            {
                PharmacyLicenseContext.CodeRequired,
                PharmacyLicenseContext.CodePending,
                PharmacyLicenseContext.CodeRevoked,
                PharmacyLicenseContext.CodeRejected,
                PharmacyLicenseContext.CodeExpired,
            })
            {
                // Terminal: leaves the retry queue, never re-sent silently.
                Assert.True(PushRejection.IsTerminal("sale", code), code);
                var arabic = PushRejection.Arabic("sale", code);
                Assert.Contains("ترخيص الصيدلية", arabic);
                Assert.Contains("مش هتتعاد محاولتها", arabic);
            }
            // A grocery sale refusal of another kind is not swallowed by this rule.
            Assert.False(PushRejection.IsTerminal("sale", "SOME_OTHER_REASON"));
        }

        // ---- C-11: stale / unknown / expired stamps refuse medicine only ----

        [Fact]
        public void C11_StaleOrUnknownLicenseState_RefusesMedicine_Only()
        {
            // Verified 25 hours ago: past the 24-hour offline window (افتراض).
            var stale = Ctx("approved", verifiedAt: Now0.AddHours(-25));
            var staleSale = Sale(stale);
            var ex = Assert.Throws<MedicineSaleRefusedException>(() => staleSale.AddLine(MedicineLine()));
            Assert.Equal(PharmacyLicenseContext.CodeStale, ex.Code);
            staleSale.AddLine(GroceryLine());
            Assert.Single(staleSale.Lines);

            // Inside the window (23h) the same stamp still sells.
            var fresh = Sale(Ctx("approved", verifiedAt: Now0.AddHours(-23)));
            fresh.AddLine(MedicineLine());
            Assert.Single(fresh.Lines);

            // Never verified, unknown status, and expired licence: all closed.
            Assert.Equal(PharmacyLicenseContext.CodeStale,
                Assert.Throws<MedicineSaleRefusedException>(() =>
                    Sale(new PharmacyLicenseContext
                    {
                        MerchantType = "pharmacy", Status = "approved", Clock = () => Now0,
                    }).AddLine(MedicineLine())).Code);
            Assert.Equal(PharmacyLicenseContext.CodeRequired,
                Assert.Throws<MedicineSaleRefusedException>(() =>
                    Sale(Ctx("something-else")).AddLine(MedicineLine())).Code);
            var expired = Assert.Throws<MedicineSaleRefusedException>(() =>
                Sale(Ctx("approved", expiresAt: Now0.AddDays(-1))).AddLine(MedicineLine()));
            Assert.Equal(PharmacyLicenseContext.CodeExpired, expired.Code);
            Assert.Contains("منتهي", expired.Message);

            // A type flip away from pharmacy stops medicine even with an
            // approved stamp (the gate reads type AND licence together).
            Assert.Throws<MedicineSaleRefusedException>(() =>
                Sale(Ctx("approved", merchantType: "grocery")).AddLine(MedicineLine()));
        }

        // ---- C-12: a catalogue medicine rung by barcode follows the licence ----

        [Fact]
        public void C12_BarcodeLookup_Medicine_Follows_License()
        {
            // The till builds the line from the catalogue row (barcode hit
            // included): DeclaredMedicine carries the product's medicine
            // definition, so a plain-named flagged product is gated too.
            var product = new RetailProduct
            {
                Id = "p-1", Name = "صنف", NameAr = "صنف", Price = 10m,
                Barcode = "6220001", IsMedicine = true,
            };
            Assert.True(MedicineGate.IsMedicineProduct(product));

            var revoked = Sale(Ctx("revoked"));
            Assert.Throws<MedicineSaleRefusedException>(() => revoked.AddLine(new SaleLine
            {
                ProductId = product.Id, Name = product.NameAr, Qty = 1,
                UnitPrice = product.Price, DeclaredMedicine = MedicineGate.IsMedicineProduct(product),
            }));
            Assert.Empty(revoked.Lines);

            var approved = Sale(Approved());
            approved.AddLine(new SaleLine
            {
                ProductId = product.Id, Name = product.NameAr, Qty = 1,
                UnitPrice = product.Price, DeclaredMedicine = MedicineGate.IsMedicineProduct(product),
            });
            Assert.Single(approved.Lines);
        }

        // ---- C-13: the profile answer carries the stamp to the gate ----

        [Fact]
        public void C13_Profile_CarriesLicenseState_AndRevokeLands()
        {
            string status;
            DateTimeOffset? expiresAt;
            Assert.True(PharmacyLicenseStamp.TryParseProfile(
                "{\"id\":\"m-1\",\"type\":\"pharmacy\",\"pharmacy_license_status\":\"approved\"," +
                "\"pharmacy_license_expires_at\":\"2027-01-01T00:00:00Z\"}",
                out status, out expiresAt));
            Assert.Equal("approved", status);
            Assert.True(expiresAt.HasValue);

            var license = Ctx("none");
            license.ApplyStamp("pharmacy", status, expiresAt, Now0);
            var sale = Sale(license);
            sale.AddLine(MedicineLine());
            Assert.Single(sale.Lines);

            // The next sync answer says revoked: the next AddLine refuses.
            Assert.True(PharmacyLicenseStamp.TryParseProfile(
                "{\"id\":\"m-1\",\"type\":\"pharmacy\",\"pharmacy_license\":{\"status\":\"revoked\"}}",
                out status, out expiresAt));
            license.ApplyStamp("pharmacy", status, expiresAt, Now0);
            Assert.Throws<MedicineSaleRefusedException>(() => sale.AddLine(MedicineLine()));
            Assert.Single(sale.Lines);

            // A profile with no licence fields parses as no stamp (fail-closed).
            Assert.False(PharmacyLicenseStamp.TryParseProfile(
                "{\"id\":\"m-1\",\"type\":\"grocery\"}", out status, out expiresAt));
            Assert.Null(status);
        }

        // ---- C-14: a distinct Arabic sentence per state ----

        [Fact]
        public void C14_RefusalMessages_Distinct_PerState()
        {
            var messages = new Dictionary<string, string>();
            foreach (var status in new[] { "none", "pending", "revoked", "rejected" })
            {
                var refusal = Ctx(status).Refusal;
                Assert.NotNull(refusal);
                messages[status] = refusal.Message;
            }
            messages["expired"] = Ctx("approved", expiresAt: Now0.AddDays(-1)).Refusal.Message;
            messages["stale"] = Ctx("approved", verifiedAt: Now0.AddHours(-25)).Refusal.Message;

            Assert.Equal(6, new HashSet<string>(messages.Values).Count);
            Assert.Contains("قيد المراجعة", messages["pending"]);
            Assert.Contains("اتلغى", messages["revoked"]);
            Assert.Contains("اترفض", messages["rejected"]);
            Assert.Contains("منتهي", messages["expired"]);
            Assert.Contains("24 ساعة", messages["stale"]);

            // Approved never produces a refusal.
            Assert.Null(Approved().Refusal);
            Assert.True(Approved().MedicineSellingAllowed);
        }

        // ---- C-15: publishing to customer apps stays refused, approved included ----

        [Theory]
        [InlineData("دواء كحة", null, "عام")]
        [InlineData("Cough item", "دوا كحة", "")]
        [InlineData("ادوية", null, null)]
        public async Task C15_Approved_StillRefusesPublish_MedicineNamed(
            string name, string nameAr, string category)
        {
            var creator = new ProductCreator(new SyncClient("https://x", "k"), "m-1",
                localOnly: false, license: Approved());
            var ex = await Assert.ThrowsAsync<PublishRefusalException>(
                () => creator.CreateAsync(null, new RetailProduct
                {
                    Id = "local-1", Name = name, NameAr = nameAr, Category = category, Price = 10m,
                }));
            Assert.Contains("أدوية", ex.Message);
            Assert.Contains("مش هيتنشر", ex.Message);
            Assert.Contains("صيدلية مرخصة", ex.Message);
            Assert.DoesNotContain("شغال على الكاشير", ex.Message);
        }

        [Fact]
        public async Task C15b_Approved_StillRefusesPublish_CategoryAndFlag()
        {
            var creator = new ProductCreator(new SyncClient("https://x", "k"), "m-1",
                localOnly: false, license: Approved());
            var byCategory = await Assert.ThrowsAsync<PublishRefusalException>(
                () => creator.CreateAsync(null, new RetailProduct
                {
                    Id = "local-2", Name = "صنف عام", Category = "صيدلية", Price = 10m,
                }));
            Assert.Contains("تصنيفه", byCategory.Message);
            Assert.Contains("مش هيتنشر", byCategory.Message);
            Assert.Contains("صيدلية مرخصة", byCategory.Message);
            Assert.DoesNotContain("شغال على الكاشير", byCategory.Message);

            var byFlag = await Assert.ThrowsAsync<PublishRefusalException>(
                () => creator.CreateAsync(null, new RetailProduct
                {
                    Id = "local-3", Name = "صنف عام", Category = "عام", Price = 10m, IsMedicine = true,
                }));
            Assert.Contains("معلّم كدواء", byFlag.Message);
            Assert.Contains("مش هيتنشر", byFlag.Message);
        }

        // ---- the stamp seals beside MerchantType and survives a restart ----

        [Fact]
        public void Stamp_SealsBesideMerchantType_AndRestores()
        {
            var dir = Path.Combine(Path.GetTempPath(), "pharmseal-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            try
            {
                var svc = new ActivationService(dir, "test");
                var state = new ActivationState
                {
                    MerchantId = "m-9",
                    MerchantType = "pharmacy",
                    PharmacyLicenseStatus = "approved",
                    PharmacyLicenseExpiresAt = Now0.AddMonths(6),
                    PharmacyLicenseVerifiedAtUtc = Now0,
                    DeviceId = svc.LocalDeviceId,
                    Flavor = "test",
                    ValidatedAtUtc = Now0,
                };
                svc.AdoptAccountState(state);

                var restored = new ActivationService(dir, "test").Restore();
                Assert.NotNull(restored);
                Assert.Equal("pharmacy", restored.MerchantType);
                Assert.Equal("approved", restored.PharmacyLicenseStatus);
                Assert.Equal(Now0.AddMonths(6), restored.PharmacyLicenseExpiresAt);
                Assert.Equal(Now0, restored.PharmacyLicenseVerifiedAtUtc);

                var ctx = PharmacyLicenseContext.FromState(restored, () => Now0);
                Assert.True(ctx.MedicineSellingAllowed);
            }
            finally
            {
                try { Directory.Delete(dir, true); } catch { }
            }
        }
    }
}
