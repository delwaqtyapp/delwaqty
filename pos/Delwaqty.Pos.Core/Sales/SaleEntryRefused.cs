using System;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// A sale the till refuses to record, with a code the screen can act on.
    ///
    /// The owner's rule, 8 December: the till may not record a sale in a state it
    /// cannot upload. Until this type existed the till refused these states with
    /// InvalidOperationException carrying English text - "payments do not cover
    /// total" - shown to a shop owner inside an Arabic wrapper. He reads English at
    /// the exact moment the app tells him something went wrong, and nothing
    /// downstream can key on the reason.
    ///
    /// The codes are the same strings the server's guard uses for the same states,
    /// so one vocabulary covers both sides. They are not a copy of the server's
    /// terminal set: that set is enumerated from PushRejection, and this type says
    /// nothing about what the server will refuse after the fact.
    /// </summary>
    public sealed class SaleEntryRefused : InvalidOperationException
    {
        public string Code { get; }

        public SaleEntryRefused(string code, string message) : base(message)
        {
            Code = code;
        }
    }

    /// <summary>The states the till refuses before it records anything.</summary>
    public static class SaleEntryCodes
    {
        public const string PaymentShort = "PAYMENT_SHORT";
        public const string PaymentOver = "PAYMENT_OVER";
        public const string DeferredAboveTotal = "DEFERRED_ABOVE_TOTAL";
        public const string PaymentZeroRow = "PAYMENT_ZERO_ROW";
        public const string UnknownMethod = "UNKNOWN_PAYMENT_METHOD";
        public const string CustomerRequired = "CUSTOMER_REQUIRED";
    }
}
