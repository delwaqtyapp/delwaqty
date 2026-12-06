using System;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// The transfer-reference rule, in ONE place on the till.
    ///
    /// The authority is the server: 953's _pos_transfer_ref trims the reference of spaces,
    /// tabs, newlines and carriage returns, requires 6..64 characters for a transfer
    /// method (instapay, vodafone_cash) and refuses anything else with
    /// BAD_TRANSFER_REFERENCE. This mirrors it so the till refuses at entry, in Arabic,
    /// instead of queueing an op the server will bounce - and so the sale path and the
    /// debt-collection path cannot answer differently. A rule copied twice is how two
    /// paths drift apart; that is why AttachTransfer and the collection dialog both come
    /// through here.
    /// </summary>
    public static class TransferRefRule
    {
        public const int MinLength = 6;
        public const int MaxLength = 64;

        /// <summary>The two methods that carry a transfer number. A cash or card payment has none.</summary>
        public static bool IsTransfer(string method)
        {
            return method == "instapay" || method == "vodafone_cash";
        }

        /// <summary>Trimmed the way the server trims it. Null and empty both become "".</summary>
        public static string Normalize(string transferRef)
        {
            return (transferRef ?? "").Trim().Trim('\t', '\n', '\r');
        }

        /// <summary>
        /// Null when the reference is acceptable for that method, otherwise the Arabic
        /// message to show the cashier. When <paramref name="required"/> is true a
        /// transfer method must carry a reference; the collection dialog requires it,
        /// the sale path does not (it asks for it separately, and a sale is not lost
        /// over a missing number).
        /// </summary>
        public static string Validate(string method, string transferRef, bool required)
        {
            var r = Normalize(transferRef);
            if (!IsTransfer(method))
            {
                return r.Length > 0 ? "المرجع متاح لإنستاباي وفودافون كاش فقط" : null;
            }
            if (r.Length == 0)
            {
                return required ? "رقم العملية مطلوب لإنستاباي وفودافون كاش" : null;
            }
            if (r.Length < MinLength || r.Length > MaxLength)
            {
                return "رقم العملية يجب أن يكون من 6 إلى 64 حرفا";
            }
            return null;
        }
    }
}
