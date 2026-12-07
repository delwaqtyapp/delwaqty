using System;
using System.Collections.Generic;

namespace Delwaqty.Pos.Core.Accounts
{
    /// <summary>
    /// The shop types a till can be set up as, label beside stored value.
    ///
    /// Two lists, on purpose. <see cref="Primary"/> is the front door: the four words the
    /// catalogue-import contract names (pos/docs/catalog-import.md, "Templates, one per
    /// merchant type") plus "حاجة تانية". <see cref="All"/> is the full set the till already
    /// offered, so a man selling vegetables or running a juice shop still finds his word -
    /// a front door that hides the room is not simpler, it is a smaller room.
    ///
    /// The mapping, written down because every one of these was a decision:
    ///
    ///   label he reads     stored merchants.type   why
    ///   ------------------ ------------------------ ----------------------------------------
    ///   بقالة              grocery                the contract's grocery template
    ///   لحوم               butcher                796's whitelist has butcher, not meat -
    ///                                              see the note under <see cref="MeatStoredValue"/>
    ///   مستلزمات البيت     general                neither 'household' nor 'home' is in 796's
    ///                                              whitelist (it has home in the CHECK but not
    ///                                              in c_types), so the honest bucket is general -
    ///                                              see the note on ShopTypes.HouseholdStoredValue
    ///   صيدلية             general + local flag   pharmacy was PURGED from merchants.type by
    ///                                              435 (owner decision 2026-11-24) and 445 rebuilt
    ///                                              the constraint without it. His later ruling puts
    ///                                              pharmacy inside the cashier, so the type stays
    ///                                              legal and the pharmacy-ness is a local flag -
    ///                                              see ShopFlags
    ///
    /// A stored value that the server does not whitelist is silently rewritten to 'general'
    /// by cashier_create_shop (796:58-61, :73-75), so a wrong value here is not an error the
    /// shop sees - it is a shop filed under the wrong type, which is the key
    /// get_commission_rate('merchant', type) looks up. That is why the tests assert every
    /// value in this file against a copy of 796's list.
    /// </summary>
    public sealed class ShopTypeChoice
    {
        public string Value { get; set; }
        public string Label { get; set; }
        /// <summary>On the front door: four words he recognises, plus "حاجة تانية".</summary>
        public bool Primary { get; set; }
        /// <summary>The shop is a pharmacy at the till. Stored locally, never in merchants.type.</summary>
        public bool Pharmacy { get; set; }
        public override string ToString() { return Label; }
    }

    public static class ShopTypes
    {
        /// <summary>
        /// What a meat shop is stored as. 796:58-61 whitelists 'butcher' and 'vegetables'
        /// and not 'meat', so 'meat' - legal in merchants_type_check since 445 - would be
        /// rewritten to 'general' on the way in and the shop would be filed as a general
        /// store. If the stored value should be 'meat', that is a one-line migration to
        /// 796's whitelist and it needs a number from main; until then the label is his
        /// word and the stored value is the one the server keeps.
        /// </summary>
        public const string MeatStoredValue = "butcher";

        /// <summary>
        /// What a household-goods shop is stored as. Neither 'household' (not a merchants.type
        /// at all) nor 'home' (in merchants_type_check, NOT in 796's c_types) survives
        /// cashier_create_shop, so both would arrive as 'general' anyway - the only difference
        /// would be a label claiming a type the server never kept. 'general' is the honest
        /// bucket for a shop selling brooms, detergent and plastic ware. If he wants a
        /// distinct stored type for it, that is a one-line migration to 796's whitelist and it
        /// needs a number from main, the same as 'meat'.
        /// </summary>
        public const string HouseholdStoredValue = "general";

        public static readonly List<ShopTypeChoice> Primary = new List<ShopTypeChoice>
        {
            new ShopTypeChoice { Value = "grocery", Label = "بقالة", Primary = true },
            new ShopTypeChoice { Value = MeatStoredValue, Label = "لحوم", Primary = true },
            new ShopTypeChoice { Value = HouseholdStoredValue, Label = "مستلزمات البيت", Primary = true },
            new ShopTypeChoice { Value = "general", Label = "صيدلية", Primary = true, Pharmacy = true },
        };

        /// <summary>"حاجة تانية" - opens <see cref="All"/> rather than being a type of its own.</summary>
        public const string MoreLabel = "حاجة تانية";

        public static readonly List<ShopTypeChoice> All = new List<ShopTypeChoice>
        {
            new ShopTypeChoice { Value = "grocery", Label = "بقالة" },
            new ShopTypeChoice { Value = "supermarket", Label = "سوبر ماركت" },
            new ShopTypeChoice { Value = "restaurant", Label = "مطعم" },
            new ShopTypeChoice { Value = "cafe", Label = "كافيه" },
            new ShopTypeChoice { Value = "bakery", Label = "مخبز" },
            new ShopTypeChoice { Value = "sweets", Label = "حلواني" },
            new ShopTypeChoice { Value = MeatStoredValue, Label = "جزارة" },
            new ShopTypeChoice { Value = "vegetables", Label = "خضار وفاكهة" },
            new ShopTypeChoice { Value = "fruits", Label = "فاكهة" },
            new ShopTypeChoice { Value = "dairy", Label = "ألبان" },
            new ShopTypeChoice { Value = "spices", Label = "عطارة" },
            new ShopTypeChoice { Value = "juice_shop", Label = "عصير" },
            new ShopTypeChoice { Value = "general", Label = "محل عام" },
            new ShopTypeChoice { Value = "other", Label = "حاجة تانية" },
        };

        /// <summary>
        /// The values cashier_create_shop accepts, copied from 796_cashier_create_shop.sql
        /// (:58-61). Anything outside this list is rewritten to 'general' by the server, so
        /// the test asserts this file against it. When 796 changes, this list changes with
        /// it in the same PR.
        /// </summary>
        public static readonly string[] ServerAccepts =
        {
            "grocery", "supermarket", "restaurant", "cafe", "bakery", "sweets",
            "butcher", "vegetables", "fruits", "dairy", "spices", "juice_shop",
            "general", "other",
        };

        public static ShopTypeChoice ByValue(string value)
        {
            foreach (var t in All)
                if (string.Equals(t.Value, value, StringComparison.Ordinal)) return t;
            return null;
        }

        /// <summary>True when the server will keep this value rather than rewriting it.</summary>
        public static bool IsStoredAsChosen(string value)
        {
            foreach (var v in ServerAccepts)
                if (string.Equals(v, value, StringComparison.Ordinal)) return true;
            return false;
        }
    }
}
