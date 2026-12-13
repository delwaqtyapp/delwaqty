using System;
using System.Linq;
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

        /// <summary>
        /// Zero and negative are the same branch in AddPayment, and zero is the one a
        /// cashier reaches by fat-fingering the amount field - a shop-floor event, not a
        /// theoretical one. Coverage, not a red-first proof: both were refused before the
        /// code existed, so these cases are green on the code they land with.
        /// </summary>
        [Theory]
        [InlineData(0.0)]
        [InlineData(-5.0)]
        public void A_Zero_Or_Negative_Payment_Is_Refused_With_A_Code(double amount)
        {
            var s = OneLine();
            var ex = Assert.Throws<SaleEntryRefused>(() => s.AddPayment("cash", (decimal)amount));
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

        // Assert.IsType<T> returns the typed value, which keeps this inside C# 7.3:
        // the project does not enable nullable reference types, so the null-forgiving
        // operator is a compile error here (CS8370) rather than a style choice.
        private static SaleEntryRefused Capture(Action act)
        {
            return Assert.IsType<SaleEntryRefused>(Record.Exception(act));
        }

        /// <summary>
        /// The point of the set is not that each refusal fires - it is that the four are
        /// refused together and each one is distinguishable from the others by what it
        /// says. Without this test a future edit could collapse two messages into one and
        /// every individual case would still pass.
        ///
        /// The declared code list is read from SaleEntryCodes by reflection, so a code
        /// added without a case here fails this test rather than slipping through.
        /// </summary>
        [Fact]
        public void Every_Refusal_Is_Distinguishable_From_Every_Other()
        {
            var all = new[]
            {
                Capture(() => { var s = OneLine(); s.AddPayment("cash", 150m); s.Close(); }),
                Capture(() => { var s = OneLine(); s.CustomerId = "cust-1"; s.AddPayment("deferred", 150m); s.Close(); }),
                Capture(() => { var s = OneLine(); s.AddPayment("cash", 0m); }),
                Capture(() => { var s = OneLine(); s.AddPayment("crypto", 10m); }),
                Capture(() => { var s = OneLine(); s.AddPayment("deferred", 20m); s.Close(); }),
            };

            Assert.Equal(all.Length, all.Select(x => x.Code).Distinct().Count());
            Assert.Equal(all.Length, all.Select(x => x.Message).Distinct().Count());

            // PAYMENT_SHORT is declared and unreachable: Close() balances an uncovered
            // remainder to cash, so the till cannot be short when it closes. Named here
            // rather than quietly excluded, so a code that becomes unreachable by
            // accident is not hidden behind the same list as the one that is unreachable
            // by design.
            var unreachableByDesign = new[] { SaleEntryCodes.PaymentShort };

            var declared = typeof(SaleEntryCodes)
                .GetFields(System.Reflection.BindingFlags.Public | System.Reflection.BindingFlags.Static)
                .Select(f => (string)f.GetValue(null))
                .Except(unreachableByDesign)
                .OrderBy(x => x, StringComparer.Ordinal)
                .ToArray();
            Assert.Equal(declared, all.Select(x => x.Code).OrderBy(x => x, StringComparer.Ordinal).ToArray());
        }
    }
}
