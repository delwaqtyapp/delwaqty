using System;

namespace Delwaqty.Pos.Core.Auth
{
    /// <summary>What a resolve_my_merchant() answer actually said.</summary>
    public enum ShopAnswerKind
    {
        /// <summary>A shop id the account may act for.</summary>
        Shop,

        /// <summary>The documented answer for an account with no shop.</summary>
        NoShop,

        /// <summary>An answer this build cannot read. Not the same thing as NoShop.</summary>
        Unreadable,
    }

    /// <summary>
    /// resolve_my_merchant()'s answer, classified.
    ///
    /// The two failures are not the same thing. "This account has no shop" opens
    /// the create-my-shop screen, which is right. An answer the client cannot read
    /// must not open it: the account may well have a shop, and choosing "بعدين"
    /// there runs the till unlinked for the whole day, with every sale staying on
    /// the device and nobody told.
    /// </summary>
    public sealed class ShopAnswer
    {
        /// <summary>How much of an unreadable answer travels into the error line.</summary>
        public const int RawLimit = 120;

        public ShopAnswerKind Kind { get; private set; }

        /// <summary>The shop id in "D" form when Kind is Shop; otherwise null.</summary>
        public string ShopId { get; private set; }

        /// <summary>The trimmed answer, truncated to RawLimit, for the error line.</summary>
        public string Raw { get; private set; }

        public static ShopAnswer Parse(string json)
        {
            // PostgREST answers a null uuid as `null` and a uuid as `"uuid"`.
            var raw = (json ?? "").Trim().Trim('"').Trim();
            if (raw.Length == 0 || string.Equals(raw, "null", StringComparison.OrdinalIgnoreCase))
                return new ShopAnswer { Kind = ShopAnswerKind.NoShop, Raw = raw };

            Guid id;
            if (Guid.TryParse(raw, out id))
                return new ShopAnswer { Kind = ShopAnswerKind.Shop, ShopId = id.ToString("D"), Raw = raw };

            return new ShopAnswer
            {
                Kind = ShopAnswerKind.Unreadable,
                Raw = raw.Length > RawLimit ? raw.Substring(0, RawLimit) : raw,
            };
        }
    }
}
