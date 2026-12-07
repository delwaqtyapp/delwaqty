using System;
using Delwaqty.Pos.Core.Sales;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The owner's rule, 8 December: the till may not record a sale in a state it
    /// cannot upload, and it must say so in the shop's language with the next step in
    /// the same sentence.
    ///
    /// Today the till does refuse these states - SaleBuilder throws - but it throws
    /// InvalidOperationException carrying English text, and the payment dialog shows it
    /// inside an Arabic wrapper: "لا يمكن إتمام البيع: payments do not cover total". A
    /// shop owner reads English at the moment the app tells him something went wrong,
    /// and nothing downstream can key on the reason.
    ///
    /// One state is deliberately absent: PAYMENT_SHORT. The till cannot produce it,
    /// because Close() adds a cash payment for any uncovered remainder when there is no
    /// deferred part and no customer. The server's PAYMENT_SHORT guards a payload built
    /// by something else; the client balancing to cash is the behaviour, not a gap.
    ///
    /// Every message is asserted to carry no Latin letter at all. That is the check for
    /// the failure mode this kind of change always has: a translated template with an
    /// English identifier left inside it, which reads as correct to anyone who does not
    /// read Arabic.
    /// </summary>
    public class SaleEntryRefusalTests
    {
        private static SaleBuilder OneLine(decimal price = 100m)
        {
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "صنف", Qty = 1, UnitPrice = price });
            return s;
        }

        private static void AssertShopLanguage(SaleEntryRefused ex)
        {
            Assert.Matches("[\u0621-\u064A]", ex.Message);
            Assert.DoesNotMatch("[A-Za-z]", ex.Message);
        }

        [Fact]
        public void An_Overpayment_Is_Refused_With_A_Code()
        {
            var s = OneLine();
            s.AddPayment("cash", 150m);
            var ex = Assert.Throws<SaleEntryRefused>(() => s.Close());
            Assert.Equal(SaleEntryCodes.PaymentOver, ex.Code);
            AssertShopLanguage(ex);
        }

        [Fact]
        public void A_Deferred_Amount_Above_The_Total_Is_Refused_With_A_Code()
        {
            var s = OneLine();
            s.CustomerId = "cust-1";
            s.AddPayment("deferred", 150m);
            var ex = Assert.Throws<SaleEntryRefused>(() => s.Close());
            Assert.Equal(SaleEntryCodes.DeferredAboveTotal, ex.Code);
            AssertShopLanguage(ex);
        }

        [Fact]
        public void A_Zero_Payment_Row_Is_Refused_With_A_Code()
        {
            var s = OneLine();
            var ex = Assert.Throws<SaleEntryRefused>(() => s.AddPayment("cash", 0m));
            Assert.Equal(SaleEntryCodes.PaymentZeroRow, ex.Code);
            AssertShopLanguage(ex);
        }

        [Fact]
        public void An_Unknown_Method_Is_Refused_With_A_Code()
        {
            var s = OneLine();
            var ex = Assert.Throws<SaleEntryRefused>(() => s.AddPayment("crypto", 10m));
            Assert.Equal(SaleEntryCodes.UnknownMethod, ex.Code);
            AssertShopLanguage(ex);
        }
    }
}
