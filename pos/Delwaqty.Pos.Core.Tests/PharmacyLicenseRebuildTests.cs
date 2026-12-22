using System;
using System.IO;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Import;
using Delwaqty.Pos.Core.Licensing;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Microsoft.Data.Sqlite;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The #1903 values rebuilt over the merged 1355 gate: medicine
    /// lines in an open cart are blocked by name at pay time when the
    /// proof stops holding (the rest of the cart intact), and the
    /// activation stamp is written only from a pull verdict, judged by
    /// the server's approved flag alone. Grocery is never gated.
    /// </summary>
    public class PharmacyLicenseRebuildTests
    {
        private static readonly DateTimeOffset Now =
            new DateTimeOffset(2026, 12, 12, 12, 0, 0, TimeSpan.Zero);

        private static PharmacyLicenseState Approved()
        {
            return new PharmacyLicenseState
            {
                Status = "approved",
                Approved = true,
                ExpiresOn = new DateTime(2027, 6, 1),
                LastVerifiedAt = Now,
            };
        }

        private static PharmacyLicenseState Revoked()
        {
            return new PharmacyLicenseState
            {
                Status = "revoked",
                Approved = false,
                LastVerifiedAt = Now,
            };
        }

        // ---- open cart at pay time

        [Fact]
        public void A_Revoke_After_AddLine_Blocks_The_Medicine_Line_By_Name_And_Leaves_The_Rest()
        {
            var licensed = true;
            var sale = new SaleBuilder { PharmacyLicensedProvider = () => licensed };
            sale.AddLine(new SaleLine
            {
                ProductId = "p-med", Name = "دواء كحة", Qty = 1, UnitPrice = 40m,
                DeclaredMedicine = true,
            });
            sale.AddLine(new SaleLine
            {
                ProductId = "p-gro", Name = "عصير برتقال", Qty = 2, UnitPrice = 10m,
            });

            licensed = false;
            var blocked = MedicineCartCheck.BlockedLines(sale.Lines, () => licensed);
            var only = Assert.Single(blocked);
            Assert.Equal("دواء كحة", only.Name);

            var message = MedicineCartCheck.RefusalMessage(blocked, Revoked(), Now);
            Assert.Contains("دواء كحة", message);
            Assert.Contains("اتلغى", message);
            Assert.DoesNotContain("عصير برتقال", message);

            // The refusal touched nothing: both lines stand, no payment
            // was added, and taking the medicine off lets the rest close.
            Assert.Equal(2, sale.Lines.Count);
            Assert.Empty(sale.Payments);
            sale.RemoveLineAt(0);
            sale.Close();
            Assert.Single(sale.Payments);
            Assert.Equal(20m, sale.Payments[0].Amount);
        }

        [Fact]
        public void A_Quick_Medicine_Line_Without_A_Product_Id_Is_Blocked()
        {
            // CartAvailabilityCheck exempts quick lines (no catalogue row
            // to re-read); the medicine check must not.
            var licensed = true;
            var sale = new SaleBuilder { PharmacyLicensedProvider = () => licensed };
            sale.AddLine(new SaleLine { Name = "دوا كحة", Qty = 1, UnitPrice = 40m });

            licensed = false;
            var blocked = MedicineCartCheck.BlockedLines(sale.Lines, () => licensed);
            Assert.Single(blocked);
            Assert.Throws<MedicineSaleRefusedException>(() => sale.Close());
            Assert.Empty(sale.Payments);
        }

        [Fact]
        public void A_Grocery_Cart_Is_Never_Blocked_By_The_License()
        {
            var sale = new SaleBuilder { PharmacyLicensedProvider = () => true };
            sale.AddLine(new SaleLine { Name = "عصير برتقال", Qty = 1, UnitPrice = 10m });
            sale.AddLine(new SaleLine { Name = "دوار الشمس", Qty = 1, UnitPrice = 5m });

            Assert.Empty(MedicineCartCheck.BlockedLines(sale.Lines, () => false));
            Assert.Empty(MedicineCartCheck.BlockedLines(sale.Lines, null));
            Assert.Empty(MedicineCartCheck.BlockedLines(sale.Lines,
                () => { throw new InvalidOperationException("store unreadable"); }));
        }

        [Fact]
        public void A_Licensed_Cart_Is_Never_Blocked()
        {
            var sale = new SaleBuilder { PharmacyLicensedProvider = () => true };
            sale.AddLine(new SaleLine
            {
                Name = "دواء كحة", Qty = 1, UnitPrice = 40m, DeclaredMedicine = true,
            });
            Assert.Empty(MedicineCartCheck.BlockedLines(sale.Lines, () => true));
            sale.Close();
            Assert.Single(sale.Payments);
        }

        // ---- the activation stamp

        [Fact]
        public void Approved_False_Never_Licenses_Even_With_Approved_Status_And_A_Future_Expiry()
        {
            // The stamp is judged by the server's approved verdict, never
            // recomputed from status and expiry: a state that reads
            // approved and unexpired but carries approved=false (shop
            // standing, a withdrawn proof) is not a license.
            var s = Approved();
            s.Approved = false;
            Assert.False(s.IsLicensed(Now));
            var refusal = PharmacyLicenseRefusal.For(s, Now);
            Assert.NotNull(refusal);
            Assert.Equal(PharmacyLicenseRefusal.CodeRequired, refusal.Code);
        }

        [Fact]
        public void The_Stamp_Round_Trips_Through_The_Activation_State()
        {
            var state = new ActivationState { MerchantId = "m-1", MerchantType = "pharmacy" };
            Assert.Null(PharmacyLicenseStamp.FromState(state));

            PharmacyLicenseStamp.StampInto(state, Approved());
            var stamped = PharmacyLicenseStamp.FromState(state);
            Assert.NotNull(stamped);
            Assert.True(stamped.Approved);
            Assert.Equal("approved", stamped.Status);
            Assert.Equal(new DateTime(2027, 6, 1), stamped.ExpiresOn);
            Assert.Equal(Now, stamped.LastVerifiedAt);
            Assert.True(stamped.IsLicensed(Now));
            Assert.Null(PharmacyLicenseRefusal.For(stamped, Now));
        }

        [Fact]
        public void A_Revoked_Stamp_Closes_The_Gate_With_The_Revoked_Sentence()
        {
            var state = new ActivationState { MerchantId = "m-1", MerchantType = "pharmacy" };
            PharmacyLicenseStamp.StampInto(state, Approved());
            PharmacyLicenseStamp.StampInto(state, Revoked());

            var stamped = PharmacyLicenseStamp.FromState(state);
            Assert.False(stamped.IsLicensed(Now));
            var refusal = PharmacyLicenseRefusal.For(stamped, Now);
            Assert.Equal(PharmacyLicenseRefusal.CodeRevoked, refusal.Code);
            Assert.Contains("اتلغى", refusal.Message);
        }

        [Fact]
        public void A_Stale_Stamp_Refuses_With_The_Stale_Sentence()
        {
            var stale = Approved();
            stale.LastVerifiedAt = Now.AddHours(-25);
            var refusal = PharmacyLicenseRefusal.For(stale, Now);
            Assert.Equal(PharmacyLicenseRefusal.CodeStale, refusal.Code);
            Assert.Contains("24 ساعة", refusal.Message);

            var expired = Approved();
            expired.ExpiresOn = new DateTime(2026, 12, 11);
            Assert.Equal(PharmacyLicenseRefusal.CodeExpired,
                PharmacyLicenseRefusal.For(expired, Now).Code);

            var submitted = new PharmacyLicenseState
            {
                Status = "submitted", Approved = false, LastVerifiedAt = Now,
            };
            Assert.Equal(PharmacyLicenseRefusal.CodePending,
                PharmacyLicenseRefusal.For(submitted, Now).Code);
        }

        [Fact]
        public void Only_A_Pull_Verdict_Stamps_And_It_Stamps_The_Server_Approved_Flag()
        {
            var path = Path.Combine(Path.GetTempPath(),
                "stamp-1355-" + Guid.NewGuid().ToString("N") + ".db");
            try
            {
                using (var cache = new RetailCatalogCache(path))
                {
                    var pull = "{\"ok\":true,\"server_time\":\"2026-12-12T10:00:00Z\","
                        + "\"pharmacy_license\":{\"status\":\"approved\",\"approved\":true,\"expires_at\":\"2027-06-01\"},"
                        + "\"products\":[],\"products_deleted\":[],\"customers\":[],\"debt\":[],"
                        + "\"open_shift\":null,\"cursor\":{\"products_since\":\"2026-12-12T10:00:00Z\","
                        + "\"customers_since\":null,\"ledger_after\":null}}";
                    var summary = PullApplier.Apply(pull, cache);
                    var state = new ActivationState { MerchantId = "m-1", MerchantType = "pharmacy" };
                    PharmacyLicenseStamp.StampInto(state, summary.PharmacyLicense);
                    var stamped = PharmacyLicenseStamp.FromState(state);
                    Assert.True(stamped.IsLicensed(
                        new DateTimeOffset(2026, 12, 12, 12, 0, 0, TimeSpan.Zero)));

                    // The same pull shape with approved=false: status and
                    // expiry read fine, the stamp still refuses.
                    var pull2 = pull.Replace("\"approved\":true", "\"approved\":false");
                    var summary2 = PullApplier.Apply(pull2, cache);
                    PharmacyLicenseStamp.StampInto(state, summary2.PharmacyLicense);
                    Assert.False(PharmacyLicenseStamp.FromState(state).IsLicensed(
                        new DateTimeOffset(2026, 12, 12, 12, 0, 0, TimeSpan.Zero)));
                }
            }
            finally { SqliteConnection.ClearAllPools(); if (File.Exists(path)) File.Delete(path); }
        }

        // ---- imported medicine lands flagged in the till catalogue

        [Fact]
        public void An_Imported_Medicine_Lands_Flagged_And_The_Flag_Rides_The_Override()
        {
            var path = Path.Combine(Path.GetTempPath(),
                "import-1355-" + Guid.NewGuid().ToString("N") + ".db");
            try
            {
                using (var cache = new RetailCatalogCache(path))
                {
                    var sink = new LocalCatalogImportSink(cache, () => "local-med1");
                    var door = new CatalogImportDoor(sink, () => Approved(), () => Now);
                    var text = "item_id,barcode,name_ar,name_en,category,unit,price,compare_at_price,stock,image,image_url,sku,available\r\n"
                        + ",6221031234601,بنادول اكسترا,,مسكنات,pack,45.00,,60,,,,1\r\n";
                    var preview = door.Preview(text, null);
                    Assert.Equal(1, preview.NewCount);
                    var result = door.Apply(preview, false);
                    Assert.True(result.Applied);

                    var p = cache.ById("local-med1");
                    Assert.NotNull(p);
                    Assert.True(p.IsMedicine);
                    Assert.Contains("is_medicine", p.ImportOverride);

                    // The flag survives the override re-apply a pull runs.
                    var pulled = new RetailProduct { Id = "local-med1", IsMedicine = false };
                    Assert.True(ImportOverride.ApplyTo(pulled, p.ImportOverride));
                    Assert.True(pulled.IsMedicine);
                }
            }
            finally { SqliteConnection.ClearAllPools(); if (File.Exists(path)) File.Delete(path); }
        }
    }
}
