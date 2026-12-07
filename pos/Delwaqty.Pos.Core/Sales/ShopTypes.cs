using System.Collections.Generic;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// The shop types the till offers when a merchant names his shop.
    ///
    /// The list lives in Core rather than in the window so a test can read it: a list of
    /// values that the server will store is not a piece of layout, and the drift this
    /// file exists to prevent was invisible while it sat inside a XAML code-behind.
    ///
    /// Every Value here must be in `merchants_type_check` (000_baseline.sql). The server
    /// maps anything else to 'general' rather than refusing it, so a value the constraint
    /// does not allow is not an error the merchant sees - it is a shop silently created as
    /// something else. Two were wrong when this list moved:
    ///
    ///  - 'juice_shop' was offered and is not in the constraint, so a juice shop was
    ///    created as 'general'. It is removed rather than mapped: a merchant choosing
    ///    "عصير" and getting a general shop is the lie, not the missing label.
    ///  - 'pharmacy' is in the constraint and was missing from the till, which is the
    ///    merchant type the owner asked for on 7 December.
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
            new Type { Value = "vegetables", Label = "خضار وفاكهة" },
            new Type { Value = "dairy", Label = "ألبان" },
            new Type { Value = "spices", Label = "عطارة" },
            new Type { Value = "pharmacy", Label = "صيدلية" },
            new Type { Value = "general", Label = "محل عام" },
            new Type { Value = "other", Label = "حاجة تانية" },
        };
    }
}
