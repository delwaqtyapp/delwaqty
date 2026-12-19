using System;
using System.Collections.Generic;
using System.Linq;
using Delwaqty.Pos.Core.Accounts;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// Pins the create-shop type list against the server's partition.
    /// public.is_cashier_type (migration 1207) is the authority: a value the
    /// screen offers that the server does not classify as a cashier type is a
    /// shop the staff gates refuse ('staff sales need a cashier-type shop',
    /// 445), and a cashier type the screen hides is a buyer forced to store
    /// the wrong type. The expected set below is transcribed from 1207's
    /// is_cashier_type array; change both together or not at all.
    /// </summary>
    public class ShopTypesTests
    {
        // is_cashier_type, 1207:103-116. 29 values, 'petShop' camelCase.
        private static readonly string[] ServerCashierTypes =
        {
            "food", "restaurant", "cafe", "juice_shop", "bakery", "sweets",
            "grocery", "supermarket", "pharmacy", "fruits", "vegetables",
            "butcher", "meat", "seafood", "dairy", "spices", "general",
            "electronics", "mobile", "fashion", "clothing", "shoes",
            "accessories", "perfumes", "flowers", "petShop", "furniture",
            "home", "advertising",
        };

        // is_simple_service_type, 445:134-146. None of these may reach the
        // cashier screen: the staff gates refuse every one of them.
        private static readonly string[] SimpleServiceTypes =
        {
            "service", "home_services", "plumbing", "electrical", "cleaning",
            "handyman", "carpentry", "ac_maintenance", "painting",
            "pest_control", "appliance_repair", "doctor", "clinic", "other",
            "gas", "carwash", "fitness",
        };

        [Fact]
        public void The_Screen_Offers_Exactly_The_29_Cashier_Types()
        {
            var offered = ShopTypes.CashierTypes.Select(t => t.Value).ToList();
            Assert.Equal(29, offered.Count);
            Assert.Equal(
                new HashSet<string>(ServerCashierTypes),
                new HashSet<string>(offered));
        }

        [Fact]
        public void No_Simple_Service_Type_Is_Offered()
        {
            var offered = new HashSet<string>(ShopTypes.CashierTypes.Select(t => t.Value));
            foreach (var simple in SimpleServiceTypes)
            {
                Assert.False(offered.Contains(simple),
                    "simple-service type '" + simple + "' must not be a cashier shop type");
            }
        }

        [Fact]
        public void Fruits_And_Vegetables_Are_Separate_Choices()
        {
            var fruits = ShopTypes.CashierTypes.SingleOrDefault(t => t.Value == "fruits");
            var vegetables = ShopTypes.CashierTypes.SingleOrDefault(t => t.Value == "vegetables");
            Assert.NotNull(fruits);
            Assert.NotNull(vegetables);
            Assert.NotEqual(fruits.Label, vegetables.Label);
        }

        [Fact]
        public void PetShop_Keeps_Its_CamelCase_Spelling()
        {
            // The database value is 'petShop'. 'petshop' is a different string
            // and the server refuses it; offering the wrong case would store
            // nothing the shop chose.
            Assert.Contains(ShopTypes.CashierTypes, t => t.Value == "petShop");
            Assert.DoesNotContain(ShopTypes.CashierTypes, t => t.Value == "petshop");
        }

        [Fact]
        public void Grocery_Stays_The_Default_Choice()
        {
            // CreateShopWindow selects index 0; the default a new buyer sees
            // must not drift when the list grows.
            Assert.Equal("grocery", ShopTypes.Offered[0].Value);
        }

        [Fact]
        public void A_Shop_Cannot_Choose_The_Pharmacy_Type_For_Itself()
        {
            // 1355: "approval also sets merchants.type = 'pharmacy'; the type
            // alone opens nothing". A pharmacy is a licence verdict, so the
            // create-shop screen must not offer the type to a shop that has no
            // licence - any grocery could otherwise become a pharmacy by
            // picking it from the list.
            Assert.DoesNotContain(ShopTypes.Offered, t => t.Value == ShopTypes.PharmacyType);
            Assert.Equal("PHARMACY_TYPE_LICENCE_ONLY",
                ShopTypes.SelfAssignmentRefusal(ShopTypes.PharmacyType));
            Assert.Null(ShopTypes.SelfAssignmentRefusal("grocery"));
            Assert.Null(ShopTypes.SelfAssignmentRefusal("general"));
            Assert.Null(ShopTypes.SelfAssignmentRefusal(null));

            // The type stays in the server mirror: the server still classifies
            // a pharmacy as a cashier type, and the label must resolve when
            // the licence approval writes the type onto the shop.
            Assert.Contains(ShopTypes.CashierTypes, t => t.Value == ShopTypes.PharmacyType);
            Assert.True(ShopTypes.IsCashierType(ShopTypes.PharmacyType));
            Assert.Equal("صيدلية", ShopTypes.LabelFor(ShopTypes.PharmacyType));
        }

        [Fact]
        public void The_Screen_Offers_Every_Self_Assignable_Type_And_Withholds_Only_The_Pharmacy()
        {
            // Offered is not a second list to keep in step: it is CashierTypes
            // minus the one type a shop may not pick, in the same order, with
            // the request entry last. A type added to the server mirror shows
            // up on the screen without a second edit here.
            var expected = ShopTypes.CashierTypes
                .Where(t => t.Value != ShopTypes.PharmacyType)
                .Select(t => t.Value);
            var offered = ShopTypes.Offered.Take(ShopTypes.Offered.Count - 1).Select(t => t.Value);
            Assert.Equal(expected, offered);
            Assert.Equal(ShopTypes.CashierTypes.Count - 1, ShopTypes.Offered.Count - 1);
        }

        [Fact]
        public void Every_Choice_Has_A_Unique_Value_And_A_Label()
        {
            var values = ShopTypes.CashierTypes.Select(t => t.Value).ToList();
            Assert.Equal(values.Count, new HashSet<string>(values).Count);
            Assert.All(ShopTypes.CashierTypes, t =>
            {
                Assert.False(string.IsNullOrWhiteSpace(t.Value));
                Assert.False(string.IsNullOrWhiteSpace(t.Label));
            });
        }

        [Fact]
        public void Something_Else_Is_A_Request_Not_A_Type()
        {
            // "حاجة تانية" used to store merchants.type='other', a
            // simple-service value the staff gates refuse. It is now a
            // request the admin approves, and it carries no type value.
            Assert.NotNull(ShopTypes.TypeRequest);
            Assert.True(ShopTypes.TypeRequest.IsTypeRequest);
            Assert.Null(ShopTypes.TypeRequest.Value);
            Assert.Same(ShopTypes.TypeRequest, ShopTypes.Offered[ShopTypes.Offered.Count - 1]);
            // One cashier type is withheld (the pharmacy) and the request
            // entry is added, so the count matches the mirror's.
            Assert.Equal(ShopTypes.CashierTypes.Count, ShopTypes.Offered.Count);
        }

        [Fact]
        public void A_Missing_Selection_Is_Refused_Not_Stored_As_General()
        {
            // The old client fell back to 'general' when nothing was
            // selected, storing a type nobody picked - the client twin of
            // 796's silent server fallback. A missing choice must resolve
            // as missing so the screen refuses it in words.
            string value;
            Assert.Equal(ShopTypes.Choice.Missing,
                ShopTypes.ResolveChoice(null, out value));
            Assert.Null(value);

            Assert.Equal(ShopTypes.Choice.Missing,
                ShopTypes.ResolveChoice(
                    new ShopType { Value = null, Label = "بلا قيمة" }, out value));
            Assert.Null(value);

            Assert.Equal(ShopTypes.Choice.Missing,
                ShopTypes.ResolveChoice(
                    new ShopType { Value = "", Label = "فارغ" }, out value));
            Assert.Null(value);
        }

        [Fact]
        public void General_Only_Resolves_When_General_Was_Chosen()
        {
            string value;
            var general = ShopTypes.CashierTypes.Single(t => t.Value == "general");
            Assert.Equal(ShopTypes.Choice.CashierType,
                ShopTypes.ResolveChoice(general, out value));
            Assert.Equal("general", value);

            foreach (var type in ShopTypes.CashierTypes)
            {
                Assert.Equal(ShopTypes.Choice.CashierType,
                    ShopTypes.ResolveChoice(type, out value));
                Assert.Equal(type.Value, value);
            }
        }

        [Fact]
        public void The_Request_Entry_Resolves_As_A_Request_With_No_Value()
        {
            string value;
            Assert.Equal(ShopTypes.Choice.TypeRequest,
                ShopTypes.ResolveChoice(ShopTypes.TypeRequest, out value));
            Assert.Null(value);
        }

        [Fact]
        public void LabelFor_Names_The_Suggested_Type_For_The_Shop_To_Read()
        {
            // cashier_create_shop answers UNKNOWN_SHOP_TYPE with a
            // did_you_mean key ('petshop' -> 'petShop', 1387). The
            // create-shop screen shows the suggestion in words, so
            // the key resolves to the Arabic label the list carries.
            Assert.Equal("مستلزمات حيوانات", ShopTypes.LabelFor("petShop"));
            Assert.Equal("بقالة", ShopTypes.LabelFor("grocery"));
            foreach (var type in ShopTypes.CashierTypes)
            {
                Assert.Equal(type.Label, ShopTypes.LabelFor(type.Value));
            }
            // No suggestion the screen can name: unknown, simple
            // service, misspelled and empty keys all yield null, so
            // the message falls back to the plain refusal.
            Assert.Null(ShopTypes.LabelFor("petshop"));
            Assert.Null(ShopTypes.LabelFor("other"));
            Assert.Null(ShopTypes.LabelFor("zz_no_such_type"));
            Assert.Null(ShopTypes.LabelFor(""));
            Assert.Null(ShopTypes.LabelFor(null));
        }

        [Fact]
        public void IsCashierType_Matches_The_Server_Predicate()
        {
            foreach (var value in ServerCashierTypes)
            {
                Assert.True(ShopTypes.IsCashierType(value), value + " must be a cashier type");
            }
            foreach (var value in SimpleServiceTypes)
            {
                Assert.False(ShopTypes.IsCashierType(value), value + " must not be a cashier type");
            }
            Assert.False(ShopTypes.IsCashierType("petshop"));
            Assert.False(ShopTypes.IsCashierType("GROCERY"));
            Assert.False(ShopTypes.IsCashierType(""));
            Assert.False(ShopTypes.IsCashierType(null));
        }
    }
}
