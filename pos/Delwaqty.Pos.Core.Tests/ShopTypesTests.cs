using System;
using System.Linq;
using Delwaqty.Pos.Core.Sales;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The till offers a list of shop types, and the server stores what it is given - but
    /// it maps an unknown value to 'general' rather than refusing it, so a type the
    /// database does not allow is not an error the merchant sees. It is a shop created as
    /// something else. These tests keep the offered list inside what the database allows.
    ///
    /// The Allowed array is copied from `merchants_type_check` in
    /// supabase/migrations/000_baseline.sql on purpose. A second copy of the truth is
    /// normally the defect; here the copy is the point, because a constraint change that
    /// the till does not follow is exactly what nobody notices. When the constraint moves,
    /// this test goes red and both are updated deliberately.
    /// </summary>
    public class ShopTypesTests
    {
        private static readonly string[] Allowed =
        {
            "food", "restaurant", "grocery", "supermarket", "pharmacy", "electronics",
            "fashion", "flowers", "bakery", "general", "fruits", "meat", "seafood",
            "sweets", "clothing", "shoes", "mobile", "furniture", "home", "cafe",
            "petShop", "fitness", "gas", "carwash", "perfumes", "spices", "dairy",
            "accessories", "butcher", "vegetables", "service", "home_services",
            "plumbing", "electrical", "cleaning", "handyman", "carpentry",
            "ac_maintenance", "painting", "pest_control", "appliance_repair", "doctor",
            "clinic", "other",
        };

        [Fact]
        public void Every_Offered_Type_Is_One_The_Database_Allows()
        {
            var notAllowed = ShopTypes.All
                .Select(t => t.Value)
                .Where(v => !Allowed.Contains(v, StringComparer.Ordinal))
                .ToArray();

            Assert.True(notAllowed.Length == 0,
                "the till offers types the database does not allow, so a shop is created " +
                "as 'general' without telling the merchant: " + string.Join(", ", notAllowed));
        }

        [Fact]
        public void Pharmacy_Is_Offered()
        {
            var pharmacy = ShopTypes.All.SingleOrDefault(t => t.Value == "pharmacy");
            Assert.NotNull(pharmacy);
            Assert.Equal("صيدلية", pharmacy.Label);
        }

        [Fact]
        public void No_Type_Is_Offered_Twice()
        {
            Assert.Equal(ShopTypes.All.Count, ShopTypes.All.Select(t => t.Value).Distinct().Count());
        }

        /// <summary>Same rule as the refusals: the merchant reads this list in his own
        /// language, and a label with a Latin word in it is the failure this catches.</summary>
        [Fact]
        public void No_Label_Carries_A_Latin_Letter()
        {
            foreach (var t in ShopTypes.All)
            {
                Assert.Matches("[\u0621-\u064A]", t.Label);
                Assert.DoesNotMatch("[A-Za-z]", t.Label);
            }
        }
    }
}
