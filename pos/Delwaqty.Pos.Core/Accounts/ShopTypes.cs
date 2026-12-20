using System;
using System.Collections.Generic;

namespace Delwaqty.Pos.Core.Accounts
{
    /// <summary>One choice on the create-shop screen. Value = merchants.type,
    /// label = what the shop reads. The request entry carries no value: it is
    /// not a type, it asks the admin to approve one.</summary>
    public sealed class ShopType
    {
        public string Value { get; set; }
        public string Label { get; set; }
        public bool IsTypeRequest { get; set; }
        public override string ToString() { return Label; }
    }

    /// <summary>
    /// The shop types the cashier is sold for. This list mirrors
    /// public.is_cashier_type on the server (migration 1207): every value here
    /// must be a cashier type there, spelled byte for byte ('petShop' is
    /// camelCase in the database). The server is the authority - it refuses a
    /// type it does not sell the cashier for with TYPE_NOT_CASHIER - so drift
    /// between this list and the server surfaces as a refused creation the
    /// shop can read, never as a shop silently stored under the wrong type.
    /// ShopTypesTests pins the exact set.
    /// </summary>
    public static class ShopTypes
    {
        /// <summary>"حاجة تانية": not a type. The shop writes its activity and
        /// the server records a type request for admin approval; the shop
        /// itself is created as 'general' so it can sell while it waits.</summary>
        public static readonly ShopType TypeRequest =
            new ShopType { Value = null, Label = "حاجة تانية", IsTypeRequest = true };

        public static IReadOnlyList<ShopType> CashierTypes { get; } = new List<ShopType>
        {
            new ShopType { Value = "grocery", Label = "بقالة" },
            new ShopType { Value = "supermarket", Label = "سوبر ماركت" },
            new ShopType { Value = "restaurant", Label = "مطعم" },
            new ShopType { Value = "cafe", Label = "كافيه" },
            new ShopType { Value = "bakery", Label = "مخبز" },
            new ShopType { Value = "sweets", Label = "حلواني" },
            new ShopType { Value = "butcher", Label = "جزارة" },
            new ShopType { Value = "meat", Label = "لحوم" },
            new ShopType { Value = "seafood", Label = "أسماك" },
            new ShopType { Value = "vegetables", Label = "خضار" },
            new ShopType { Value = "fruits", Label = "فاكهة" },
            new ShopType { Value = "dairy", Label = "ألبان" },
            new ShopType { Value = "spices", Label = "عطارة" },
            new ShopType { Value = "juice_shop", Label = "عصير" },
            new ShopType { Value = "food", Label = "أكل جاهز" },
            new ShopType { Value = "pharmacy", Label = "صيدلية" },
            new ShopType { Value = "electronics", Label = "إلكترونيات" },
            new ShopType { Value = "mobile", Label = "موبايل" },
            new ShopType { Value = "fashion", Label = "فاشون" },
            new ShopType { Value = "clothing", Label = "ملابس" },
            new ShopType { Value = "shoes", Label = "أحذية" },
            new ShopType { Value = "accessories", Label = "إكسسوارات" },
            new ShopType { Value = "perfumes", Label = "عطور" },
            new ShopType { Value = "flowers", Label = "زهور" },
            new ShopType { Value = "petShop", Label = "مستلزمات حيوانات" },
            new ShopType { Value = "furniture", Label = "أثاث" },
            new ShopType { Value = "home", Label = "أدوات منزلية" },
            new ShopType { Value = "advertising", Label = "إعلانات" },
            new ShopType { Value = "general", Label = "محل عام" },
        };

        /// <summary>What the screen shows: every cashier type, then the request entry.</summary>
        public static IReadOnlyList<ShopType> All { get; } = BuildAll();

        private static IReadOnlyList<ShopType> BuildAll()
        {
            var all = new List<ShopType>(CashierTypes);
            all.Add(TypeRequest);
            return all;
        }

        /// <summary>What the create-shop screen's current selection means.
        /// Missing is refused in words on the screen, never stored as a
        /// type nobody picked: the old client fell back to 'general'
        /// silently when the selection was empty, the same defect the
        /// server's alignment migration removes from cashier_create_shop.</summary>
        public enum Choice
        {
            Missing,
            CashierType,
            TypeRequest,
        }

        /// <summary>Resolve the screen's selection. A cashier type yields
        /// its value; the request entry yields no value; no selection - or
        /// a valueless entry that is not the request entry - is Missing,
        /// so the screen refuses instead of inventing 'general'.</summary>
        public static Choice ResolveChoice(ShopType selected, out string typeValue)
        {
            typeValue = null;
            if (selected == null) return Choice.Missing;
            if (selected.IsTypeRequest) return Choice.TypeRequest;
            if (string.IsNullOrEmpty(selected.Value)) return Choice.Missing;
            typeValue = selected.Value;
            return Choice.CashierType;
        }

        /// <summary>The Arabic label the screen shows for a type value, or
        /// null when the value is not a cashier type this build knows.
        /// cashier_create_shop answers UNKNOWN_SHOP_TYPE with a
        /// did_you_mean key (1387); the create-shop screen resolves it
        /// here so the suggestion reaches the shop in words. Ordinal:
        /// a misspelling never resolves to the type it nearly names.</summary>
        public static string LabelFor(string value)
        {
            if (string.IsNullOrEmpty(value)) return null;
            foreach (var type in CashierTypes)
            {
                if (string.Equals(type.Value, value, StringComparison.Ordinal)) return type.Label;
            }
            return null;
        }

        /// <summary>Client mirror of the server's is_cashier_type, for tests and
        /// early validation. Ordinal: 'petshop' is not 'petShop'.</summary>
        public static bool IsCashierType(string value)
        {
            if (string.IsNullOrEmpty(value)) return false;
            foreach (var type in CashierTypes)
            {
                if (string.Equals(type.Value, value, StringComparison.Ordinal)) return true;
            }
            return false;
        }
    }
}
