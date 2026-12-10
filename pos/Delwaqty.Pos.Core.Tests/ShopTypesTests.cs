using System;
using System.Linq;
using Delwaqty.Pos.Core.Sales;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The till offers a list of shop types, and `cashier_create_shop` (796) rewrites any
    /// value outside its own `c_types` to 'general' rather than refusing it, so a type the
    /// server does not accept is not an error the merchant sees. It is a shop created as
    /// something else. These tests keep the offered list equal to what the function
    /// accepts.
    ///
    /// `CashierCreateShopTypes` below is a copy of 796's `c_types`, and the copy is the
    /// point: a second copy of the truth is normally the defect, but here a change on
    /// either side that the other does not follow is exactly what nobody notices, so the
    /// copy turns it red.
    ///
    /// It is deliberately NOT `merchants_type_check`. The first version of this file was
    /// pinned to that constraint as it appears in 000_baseline.sql, which is a superseded
    /// definition - the constraint has been redefined by 435, 445 and 483 since - and the
    /// test stayed green through all three. A test that can only pass is worse than none.
    /// </summary>
    public class ShopTypesTests
    {
        // c_types as 796 defines it, which is the gate cashier_create_shop applies: a
        // value outside it is rewritten to 'general'. Copied here so a change on either
        // side goes red. This is deliberately NOT merchants_type_check: that constraint
        // has been redefined three times (435, 445, 483) and a copy of 000_baseline.sql
        // is a copy of a superseded schema - the first version of this test was pinned to
        // it and stayed green through three redefinitions.
        private static readonly string[] CashierCreateShopTypes =
        {
            "grocery", "supermarket", "restaurant", "cafe", "bakery", "sweets",
            "butcher", "vegetables", "fruits", "dairy", "spices", "juice_shop",
            "general", "other",
        };

        [Fact]
        public void The_Offered_List_Is_Exactly_What_Cashier_Create_Shop_Accepts()
        {
            var offered = ShopTypes.All.Select(t => t.Value).OrderBy(x => x, StringComparer.Ordinal).ToArray();
            var accepted = CashierCreateShopTypes.OrderBy(x => x, StringComparer.Ordinal).ToArray();
            Assert.Equal(accepted, offered);
        }

        [Fact]
        public void Juice_Shop_Is_Offered_Because_The_Server_Accepts_It()
        {
            // Removed once on the strength of a stale baseline. It is in c_types, so عصير
            // was creating a juice shop correctly all along.
            Assert.Contains(ShopTypes.All, t => t.Value == "juice_shop");
        }

        [Fact]
        public void Pharmacy_Is_Not_Offered_Until_The_Server_Accepts_It()
        {
            // 796's c_types does not contain pharmacy, so offering صيدلية would create a
            // general shop and never say so. The merchant type is the owner's goal and it
            // needs the server first: the constraint and c_types, then the label.
            Assert.DoesNotContain(ShopTypes.All, t => t.Value == "pharmacy");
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
