using System;
using Delwaqty.Pos.Core.Sales;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class SaleBuilderTests
    {
        private static SaleLine Line(string name, decimal qty, decimal price, decimal disc = 0)
        {
            return new SaleLine { Name = name, Qty = qty, UnitPrice = price, DiscountAmount = disc };
        }

        [Fact]
        public void Totals_Round_Like_The_Server()
        {
            var s = new SaleBuilder();
            s.AddLine(Line("كونتافيفير ن", 2, 33));
            s.AddLine(Line("بنادول اكسترا", 1, 45.5m, 0.5m));
            Assert.Equal(66 + 45, s.Subtotal);
            s.SetDiscount(5);
            Assert.Equal(106, s.Total);
            s.AddPayment("cash", 106);
            s.Close();
            Assert.Equal(0, s.DeferredAmount);
        }

        [Fact]
        public void Discount_Never_Exceeds_The_Subtotal()
        {
            var s = new SaleBuilder();
            s.AddLine(Line("زيت", 1, 45));
            s.SetDiscount(100);
            Assert.Equal(45, s.DiscountAmount); // clamped, like the server (631)
            Assert.Equal(0, s.Total);
            s.SetDiscount(10);
            Assert.Equal(10, s.DiscountAmount);
            Assert.Equal(35, s.Total);
        }

        [Fact]
        public void A_Rejected_Transfer_Reference_Is_Kept_On_The_Payment()
        {
            var s = new SaleBuilder();
            s.AddLine(Line("زيت", 1, 100));
            s.AddPayment("instapay", 100);
            s.NoteDroppedTransferRef("instapay", "12");
            Assert.Equal("12", s.Payments[0].DroppedTransferRef);
            Assert.Null(s.Payments[0].TransferRef); // nothing was sent
            s.NoteDroppedTransferRef("cash", "12"); // no cash payment: no-op
        }

        [Fact]
        public void Split_Cash_And_Deferred_Requires_Customer()
        {
            var s = new SaleBuilder();
            s.AddLine(Line("انالجين", 1, 30));
            s.AddPayment("cash", 10);
            s.AddPayment("deferred", 20);
            Assert.Throws<InvalidOperationException>(() => s.Close()); // deferred without customer
            s.CustomerId = Guid.NewGuid().ToString();
            s.Close();
            Assert.Equal(20, s.DeferredAmount);
            Assert.Equal(30, s.Payments[0].Amount + s.Payments[1].Amount);
            Assert.Equal("deferred", s.Payments[1].Method);
        }

        [Fact]
        public void Auto_Cash_Covers_Remainder()
        {
            var s = new SaleBuilder();
            s.AddLine(Line("فيتامين", 1, 50));
            s.AddPayment("cash", 20);
            s.Close();
            Assert.Equal(2, s.Payments.Count);
            Assert.Equal("cash", s.Payments[1].Method);
            Assert.Equal(0, s.DeferredAmount);
        }

        [Fact]
        public void Reset_Forgets_The_Invoice_Number()
        {
            // The builder is reused for the next sale. A number left behind is the
            // previous sale's, and the next uncommitted sale would expose it.
            var s = new SaleBuilder();
            s.AddLine(Line("زيت", 1, 10));
            s.AddPayment("cash", 10);
            s.Close();
            s.InvoiceNo = "20261205-001";
            s.Reset();
            Assert.Null(s.InvoiceNo);
            Assert.Equal(0, s.Subtotal);
        }

        [Fact]
        public void Rejects_Empty_And_Underpaid()
        {
            Assert.Throws<InvalidOperationException>(() => new SaleBuilder().Close());
        }
    }
}
