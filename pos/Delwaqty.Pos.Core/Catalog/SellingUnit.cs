using System;

namespace Delwaqty.Pos.Core.Catalog
{
    /// <summary>
    /// What a product's price is the price OF. The server's `products.base_unit_kind`
    /// holds one of five values (704): weight, piece, liter, carton, bundle. The till
    /// only needs one question answered from it - is this rung in kilos - and it needs
    /// the answer to come from the PRODUCT, not from the number the cashier typed.
    ///
    /// The till used to infer it from the quantity: `IsWeightBased = qty != Math.Floor(qty)`
    /// in MainWindow's quick-line path. That gets both cases wrong. A kilo product rung as
    /// 2 kg came out as a piece sale, and a piece product rung as 0.5 came out as a weight
    /// sale - the flag described the arithmetic, not the goods.
    /// </summary>
    public static class SellingUnit
    {
        public const string Weight = "weight";
        public const string Piece = "piece";

        /// <summary>The five kinds the server allows, so a value that is not one of them
        /// is caught here rather than becoming a shop's silent default.</summary>
        public static readonly string[] Kinds = { "weight", "piece", "liter", "carton", "bundle" };

        /// <summary>True when the price is per kilo. Anything unknown - null, empty, or a
        /// value this build has never heard of - is treated as a piece, because asking a
        /// cashier for a weight he cannot give is worse than ringing one piece.</summary>
        public static bool IsByWeight(string baseUnitKind)
        {
            return string.Equals(baseUnitKind, Weight, StringComparison.Ordinal);
        }
    }
}
