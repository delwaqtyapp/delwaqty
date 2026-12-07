using System;
using System.Collections.Generic;
using System.IO;
using Delwaqty.Pos.Core.Accounts;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The picker's table, checked against the server's own whitelist.
    ///
    /// cashier_create_shop rewrites any type it does not recognise to 'general' (796:58-61,
    /// :73-75) instead of refusing, so a value that is not whitelisted is not an error the
    /// shop ever sees - it is a shop filed under the wrong type, and merchants.type is the
    /// key get_commission_rate('merchant', type) looks up. These tests are what stands
    /// between a plausible label and a shop billed as a general store.
    /// </summary>
    public class ShopTypesTests
    {
        [Fact]
        public void Every_value_the_picker_offers_is_one_the_server_keeps()
        {
            foreach (var t in ShopTypes.Primary)
                Assert.True(ShopTypes.IsStoredAsChosen(t.Value),
                    "the front door offers '" + t.Value + "', which cashier_create_shop rewrites to general");
            foreach (var t in ShopTypes.All)
                Assert.True(ShopTypes.IsStoredAsChosen(t.Value),
                    "the full list offers '" + t.Value + "', which cashier_create_shop rewrites to general");
        }

        [Fact]
        public void The_front_door_is_the_four_words_and_one_of_them_is_a_pharmacy()
        {
            Assert.Equal(4, ShopTypes.Primary.Count);
            Assert.Single(ShopTypes.Primary.FindAll(t => t.Pharmacy));
            // The labels are what he reads; the values are what the server stores.
            Assert.Contains(ShopTypes.Primary, t => t.Label == "بقالة" && t.Value == "grocery");
            Assert.Contains(ShopTypes.Primary, t => t.Label == "لحوم");
            Assert.Contains(ShopTypes.Primary, t => t.Label == "مستلزمات البيت" && t.Value == ShopTypes.HouseholdStoredValue);
            // 'home' is in merchants_type_check and NOT in 796's c_types: offering it would
            // file the shop as general anyway, under a label that claims otherwise.
            Assert.False(ShopTypes.IsStoredAsChosen("home"));
            Assert.False(ShopTypes.IsStoredAsChosen("household"));
            Assert.Contains(ShopTypes.Primary, t => t.Label == "صيدلية");
        }

        [Fact]
        public void A_meat_shop_is_stored_as_butcher_because_the_server_does_not_accept_meat()
        {
            // 'meat' is legal in merchants_type_check since 445 and is NOT in 796's
            // whitelist. If this ever changes, the constant changes and so does the test -
            // that is the point of pinning it here rather than in a comment.
            Assert.Equal("butcher", ShopTypes.MeatStoredValue);
            Assert.False(ShopTypes.IsStoredAsChosen("meat"),
                "the server now keeps 'meat', so MeatStoredValue can become 'meat'");
            Assert.True(ShopTypes.IsStoredAsChosen(ShopTypes.MeatStoredValue));
        }

        [Fact]
        public void A_pharmacy_is_stored_as_a_legal_type_and_carries_the_local_flag()
        {
            var pharmacy = ShopTypes.Primary.Find(t => t.Pharmacy);
            Assert.Equal("general", pharmacy.Value);
            // Not a merchants.type anywhere: 435 purged it, 445 rebuilt the constraint.
            Assert.False(ShopTypes.IsStoredAsChosen("pharmacy"));
        }

        [Fact]
        public void The_full_list_has_no_duplicate_values()
        {
            var seen = new HashSet<string>();
            foreach (var t in ShopTypes.All)
                Assert.True(seen.Add(t.Value), "duplicate value in the full list: " + t.Value);
        }

        [Fact]
        public void The_pharmacy_flag_survives_a_round_trip_and_defaults_to_false()
        {
            var dir = Path.Combine(Path.GetTempPath(), "shopflags-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            try
            {
                Assert.False(ShopFlags.IsPharmacy(dir, "shop-a"));
                ShopFlags.SavePharmacy(dir, "shop-a", true);
                Assert.True(ShopFlags.IsPharmacy(dir, "shop-a"));
                Assert.False(ShopFlags.IsPharmacy(dir, "shop-b"));
                ShopFlags.SavePharmacy(dir, "shop-a", false);
                Assert.False(ShopFlags.IsPharmacy(dir, "shop-a"));
            }
            finally { try { Directory.Delete(dir, true); } catch { } }
        }

        [Fact]
        public void A_torn_flags_file_reads_as_no_flags_rather_than_throwing()
        {
            var dir = Path.Combine(Path.GetTempPath(), "shopflags-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            try
            {
                File.WriteAllText(ShopFlags.PathFor(dir), "{ not json");
                Assert.False(ShopFlags.IsPharmacy(dir, "shop-a"));
            }
            finally { try { Directory.Delete(dir, true); } catch { } }
        }
    }
}
