using System;
using System.Linq;
using Delwaqty.Pos.Core.Sales;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// A customer is not a payment method (ruling of 8 December, recorded in the todo).
    ///
    /// Close() routed an uncovered remainder to deferred whenever a customer was set, so a
    /// cashier who picked a customer for the name, typed 20 of a 25 bill and pressed confirm
    /// booked 5 as debt against a person who was never told they owed it. Both cases are
    /// reachable offline, in Core, with no network in them.
    ///
    /// The rule these pin:
    ///   1. Debt exists only where the cashier declared it - a آجل payment with an amount.
    ///   2. Every other uncovered remainder is recorded as cash, with or without a customer.
    ///   3. The confirm prompt names that cash when it is a pound or more, and stays silent
    ///      below a pound (CashAutoBalance).
    /// </summary>
    public class PaymentCloseRuleTests
    {
        private static SaleBuilder Bill(decimal total)
        {
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "صنف", Qty = 1, UnitPrice = total });
            return s;
        }

        [Fact]
        public void A_Customer_Alone_Creates_No_Debt()
        {
            // The cashier picked a customer for the name and typed part of the money. The rest
            // used to become debt; it is cash now, and the customer owes nothing.
            var s = Bill(25m);
            s.CustomerId = "cust-1";
            s.CustomerName = "أحمد";
            s.AddPayment("cash", 20m);

            s.Close();

            Assert.Empty(s.Payments.Where(p => p.Method == "deferred"));
            Assert.Contains(s.Payments, p => p.Method == "cash" && p.Amount == 5m);
            Assert.Equal(25m, s.Payments.Sum(p => p.Amount));
            Assert.Equal(0m, s.DeferredAmount);
        }

        [Fact]
        public void A_Confirm_With_No_Payment_And_A_Customer_Records_Cash_Not_Debt()
        {
            // The card customer whose amount was never typed. It closes as cash - visible in the
            // prompt - rather than as a debt nobody agreed to, and it is the whole total.
            var s = Bill(25m);
            s.CustomerId = "cust-1";

            s.Close();

            Assert.Empty(s.Payments.Where(p => p.Method == "deferred"));
            Assert.Single(s.Payments);
            Assert.Equal("cash", s.Payments[0].Method);
            Assert.Equal(25m, s.Payments[0].Amount);
        }

        [Fact]
        public void A_Confirm_With_No_Payment_And_No_Customer_Records_The_Whole_Total_As_Cash()
        {
            var s = Bill(25m);

            s.Close();

            Assert.Single(s.Payments);
            Assert.Equal("cash", s.Payments[0].Method);
            Assert.Equal(25m, s.Payments[0].Amount);
        }

        [Fact]
        public void A_Declared_Deferred_With_A_Customer_Is_Debt_And_Is_Not_Double_Counted()
        {
            // The one path that still creates a debt: the cashier chose آجل and entered 40.
            var s = Bill(100m);
            s.CustomerId = "cust-1";
            s.AddPayment("cash", 60m);
            s.AddPayment("deferred", 40m);

            s.Close();

            Assert.Equal(40m, s.Payments.Where(p => p.Method == "deferred").Sum(p => p.Amount));
            Assert.Equal(100m, s.Payments.Sum(p => p.Amount));
            Assert.Equal(1, s.Payments.Count(p => p.Method == "deferred"));
        }

        [Fact]
        public void A_Declared_Deferred_Without_A_Customer_Is_Refused()
        {
            var s = Bill(100m);
            s.AddPayment("deferred", 40m);

            var ex = Assert.Throws<InvalidOperationException>(() => s.Close());
            Assert.Contains("customer", ex.Message);
        }

        [Fact]
        public void A_Deferred_Larger_Than_The_Remainder_Is_Refused()
        {
            var s = Bill(100m);
            s.CustomerId = "cust-1";
            s.AddPayment("cash", 60m);
            s.AddPayment("deferred", 45m);

            var ex = Assert.Throws<InvalidOperationException>(() => s.Close());
            Assert.Contains("deferred exceeds", ex.Message);
        }

        [Fact]
        public void A_Part_Deferred_Leaves_The_Uncovered_Piastre_As_Cash_Not_As_More_Debt()
        {
            // 100 bill, 99.99 declared as آجل: the last piastre is cash, and the deferral is not
            // counted twice (the old double-count closed this at 199.99).
            var s = Bill(100m);
            s.CustomerId = "cust-1";
            s.AddPayment("deferred", 99.99m);

            s.Close();

            Assert.Equal(99.99m, s.Payments.Where(p => p.Method == "deferred").Sum(p => p.Amount));
            Assert.Equal(0.01m, s.Payments.Where(p => p.Method == "cash").Sum(p => p.Amount));
            Assert.Equal(100m, s.Payments.Sum(p => p.Amount));
        }

        // ---- the prompt's own rule

        [Fact]
        public void The_Prompt_Names_The_Cash_A_Confirm_With_No_Payment_Would_Record()
        {
            var s = Bill(25m);
            s.CustomerId = "cust-1";

            Assert.Equal(25m, s.CashAutoBalance());
        }

        [Fact]
        public void The_Prompt_Is_Silent_When_The_Payments_Cover_The_Bill()
        {
            var s = Bill(25m);
            s.AddPayment("cash", 25m);

            Assert.Null(s.CashAutoBalance());
        }

        [Fact]
        public void The_Prompt_Is_Silent_When_The_Only_Uncovered_Part_Is_A_Declared_Deferral()
        {
            // Nothing is auto-balanced: the cashier declared the credit, so there is nothing to
            // tell them about.
            var s = Bill(100m);
            s.CustomerId = "cust-1";
            s.AddPayment("cash", 60m);
            s.AddPayment("deferred", 40m);

            Assert.Null(s.CashAutoBalance());
        }

        [Fact]
        public void The_Prompt_Fires_At_Exactly_One_Pound_And_Stays_Silent_Below_It()
        {
            var pound = Bill(25m);
            pound.AddPayment("cash", 24m);
            Assert.Equal(1m, pound.CashAutoBalance());

            var piastre = Bill(25m);
            piastre.AddPayment("cash", 24.01m);
            Assert.Null(piastre.CashAutoBalance());
        }

        [Fact]
        public void The_Amount_The_Prompt_Names_Is_The_Amount_Close_Records()
        {
            // The prompt must not describe something other than what the code does: read it,
            // then close, then find exactly that cash row and nothing else added.
            var s = Bill(25m);
            s.CustomerId = "cust-1";
            s.AddPayment("cash", 20m);

            var named = s.CashAutoBalance();
            Assert.NotNull(named);

            s.Close();

            Assert.Equal(named.Value, s.Payments.Where(p => p.Method == "cash").Sum(p => p.Amount) - 20m);
            Assert.Equal(25m, s.Payments.Sum(p => p.Amount));
        }
    }
}
