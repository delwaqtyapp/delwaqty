using System;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Text;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The payment entry rules, moved out of PaymentDialog.AddAmount so they can be executed at all.
    /// The dialog hands over cash and had never been run by a test: Delwaqty.Pos.Core.Tests is the
    /// only test project, and the WPF project is built by CI but never executed by it.
    ///
    /// The rule worth stating on its own: for cash tendered over the remainder the till records the
    /// AMOUNT DUE, not the tendered amount. The drawer never kept the difference - the customer did,
    /// as change - and the server refuses an overpayment. That is one line away from looking wrong
    /// to someone reading it, so it is pinned here rather than left to the comment.
    /// </summary>
    public class PaymentTenderTests
    {
        [Fact]
        public void An_Exact_Payment_Records_What_Was_Tendered_And_Gives_No_Change()
        {
            var d = PaymentTender.Decide("cash", 12.50m, 12.50m);
            Assert.True(d.Accept);
            Assert.Equal(12.50m, d.RecordedAmount);
            Assert.Equal(0m, d.Change);
        }

        [Fact]
        public void One_Piastre_Over_In_Cash_Records_The_Amount_Due_And_Hands_Back_The_Difference()
        {
            var d = PaymentTender.Decide("cash", 12.51m, 12.50m);
            Assert.True(d.Accept);
            // The whole point: 12.51 was tendered, 12.50 is recorded.
            Assert.Equal(12.50m, d.RecordedAmount);
            Assert.Equal(0.01m, d.Change);
        }

        [Fact]
        public void One_Piastre_Under_Is_Recorded_As_Tendered_And_Leaves_The_Sale_Short()
        {
            var d = PaymentTender.Decide("cash", 12.49m, 12.50m);
            Assert.True(d.Accept);
            Assert.Equal(12.49m, d.RecordedAmount);
            Assert.Equal(0m, d.Change);
        }

        [Fact]
        public void Change_Is_Rounded_Away_From_Zero_When_The_Difference_Is_A_Half_Piastre()
        {
            // The dialog's inputs are two decimals, so this subtraction is exact in practice and
            // the rounding is defensive. It is pinned anyway: a half-piastre is the only input that
            // tells the two rounding modes apart, and "defensive" is what a future edit calls code
            // it does not need.
            var d = PaymentTender.Decide("cash", 10.01m, 10.005m);
            Assert.True(d.Accept);
            Assert.Equal(0.01m, d.Change);
        }

        [Theory]
        [InlineData("instapay")]
        [InlineData("vodafone_cash")]
        [InlineData("card")]
        [InlineData("deferred")]
        public void A_Method_That_Cannot_Give_Change_Refuses_An_Overpayment_And_Names_The_Amount(string method)
        {
            var d = PaymentTender.Decide(method, 20m, 12.50m);
            Assert.False(d.Accept);
            Assert.False(d.Silent);
            // The cashier has to be able to act on the sentence: it carries the amount to type.
            Assert.Contains(MoneyText.Money(12.50m), d.RefusalAr);
        }

        [Theory]
        [InlineData("cash")]
        [InlineData("card")]
        public void Nothing_Tendered_Is_Refused_Silently(string method)
        {
            // Cancelling the amount prompt, or typing zero, returns to the dialog with no message
            // today. A refusal that starts speaking there would be a new behaviour.
            var d = PaymentTender.Decide(method, 0m, 12.50m);
            Assert.False(d.Accept);
            Assert.True(d.Silent);
        }

        [Fact]
        public void A_Settled_Sale_Refuses_Silently()
        {
            var d = PaymentTender.Decide("cash", 5m, 0m);
            Assert.False(d.Accept);
            Assert.True(d.Silent);
        }

        [Fact]
        public void The_Remainder_Is_Not_Rounded()
        {
            // The extraction must not change this: every input is already two decimals, and a
            // rounding pass added here would alter behaviour while looking like a move.
            Assert.Equal(0.005m, PaymentTender.Remainder(10.005m, 10m));
        }
    }
}
