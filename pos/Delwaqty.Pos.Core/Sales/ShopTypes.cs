using System.Collections.Generic;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// The shop types the till offers when a merchant names his shop.
    ///
    /// The list is the operative gate and nothing else: `cashier_create_shop` (796) holds
    /// `c_types` and rewrites any value outside it to 'general' at the end of the function.
    /// So a type offered here that is not in c_types is not an error the merchant sees - it
    /// is a shop created as something else, silently. That is why this list is exactly
    /// c_types and why a test pins it there.
    ///
    /// Three things this file got wrong once already, recorded so they are not repeated:
    ///
    ///  - `merchants_type_check` is NOT the source. It has been dropped and re-added three
    ///    times (435 without pharmacy, 445 with juice_shop, 483 with advertising) and the
    ///    live definition is 483's. A hand copy of 000_baseline.sql is a copy of a
    ///    superseded schema, and a test built on it can only pass.
    ///  - `pharmacy` is not in c_types, so offering صيدلية creates a general shop. The
    ///    merchant type the owner asked for needs the server first - the constraint and
    ///    c_types - and the label after it, not before.
    ///  - `juice_shop` works on master: it is in c_types. It was removed once on the
    ///    strength of the stale baseline, which would have taken a working type away.
    ///
    /// `fruits` is in c_types and was offered by neither the till nor any list here.
    /// </summary>
    public static class ShopTypes
    {
        public sealed class Type
        {
            public string Value;
            public string Label;
        }

        public static readonly IReadOnlyList<Type> All = new List<Type>
        {
            new Type { Value = "grocery", Label = "بقالة" },
            new Type { Value = "supermarket", Label = "سوبر ماركت" },
            new Type { Value = "restaurant", Label = "مطعم" },
            new Type { Value = "cafe", Label = "كافيه" },
            new Type { Value = "bakery", Label = "مخبز" },
            new Type { Value = "sweets", Label = "حلواني" },
            new Type { Value = "butcher", Label = "جزارة" },
            new Type { Value = "vegetables", Label = "خضار" },
            new Type { Value = "fruits", Label = "فاكهة" },
            new Type { Value = "dairy", Label = "ألبان" },
            new Type { Value = "spices", Label = "عطارة" },
            new Type { Value = "juice_shop", Label = "عصير" },
            new Type { Value = "general", Label = "محل عام" },
            new Type { Value = "other", Label = "حاجة تانية" },
        };
    }
}
