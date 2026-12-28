using System;
using System.Linq;
using Delwaqty.Pos.Core.Sales;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// A sale where the customer defers part of the bill must close at the bill, not at
    /// the bill plus the deferred part.
    ///
    /// The defect: Close() takes the uncovered remainder (Total minus the non-deferred
    /// payments) and, when a deferred part is declared and a customer is attached, adds
    /// a payment for that WHOLE remainder instead of for the part of it that is still
    /// uncovered. The declared deferred amount is then counted twice - once as declared,
    /// once inside the remainder - and a 100 bill with 99.99 deferred closes at 199.99.
    ///
    /// Red on this commit by design: Close() refuses the sale outright, so this fails at
    /// the close and not at an assertion about the total.
    /// </summary>
    public class PartialDeferralTests
    {
        [Fact]
        public void A_Part_Deferred_Closes_At_The_Bill_Not_At_Double()
        {
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "صنف", Qty = 1, UnitPrice = 100m });
            s.CustomerId = "cust-1";
            s.AddPayment("deferred", 99.99m);

            s.Close();

            // Still closed at the bill, and still not double counted - but the uncovered
            // piastre is cash now, not more debt (8 Dec ruling: a customer is not a payment
            // method, and nothing creates debt except a declared آجل amount).
            Assert.Equal(100m, s.Payments.Sum(p => p.Amount));
            Assert.Equal(99.99m, s.Payments.Where(p => p.Method == "deferred").Sum(p => p.Amount));
            Assert.Equal(0.01m, s.Payments.Where(p => p.Method == "cash").Sum(p => p.Amount));
        }

        [Fact]
        public void A_Part_Deferred_With_Cash_Closes_At_The_Bill()
        {
            // 60 cash, 40 on credit: the cashier declares the credit part, the cash is
            // already a row, and the bill closes at 100 with 40 deferred.
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "صنف", Qty = 1, UnitPrice = 100m });
            s.CustomerId = "cust-1";
            s.AddPayment("cash", 60m);
            s.AddPayment("deferred", 40m);

            s.Close();

            Assert.Equal(100m, s.Payments.Sum(p => p.Amount));
            Assert.Equal(40m, s.Payments.Where(p => p.Method == "deferred").Sum(p => p.Amount));
        }
    }
}
