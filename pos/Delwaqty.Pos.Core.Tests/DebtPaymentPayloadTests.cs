using System;
using System.Text.Json;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// 980: an offline debt payment has to carry how the money arrived. Before this the
    /// till sent customer, amount and note, and the server wrote exactly that, so a
    /// payment taken offline reached the ledger as an unlabelled amount the owner could
    /// never match to a transfer.
    ///
    /// The method is a required argument, not an optional one, so a caller cannot forget
    /// it; and a transfer reference the server would refuse is refused here, before
    /// anything is queued, instead of becoming an op that bounces on every push.
    /// </summary>
    public class DebtPaymentPayloadTests
    {
        private static JsonElement Payload(OutboxOp op)
        {
            using (var doc = JsonDocument.Parse(op.PayloadJson))
            {
                return doc.RootElement.Clone();
            }
        }

        [Fact]
        public void Cash_Payment_Carries_Its_Method_And_No_Reference()
        {
            var op = OutboxPayloads.DebtPayment("c-1", 30m, "note", "cash", null);
            Assert.Equal("debt_payment", op.Type);
            var p = Payload(op);
            Assert.Equal("c-1", p.GetProperty("customer_id").GetString());
            Assert.Equal(30m, p.GetProperty("amount").GetDecimal());
            Assert.Equal("cash", p.GetProperty("method").GetString());
            Assert.Equal(JsonValueKind.Null, p.GetProperty("transfer_ref").ValueKind);
        }

        [Fact]
        public void Transfer_Payment_Carries_The_Trimmed_Reference()
        {
            var op = OutboxPayloads.DebtPayment("c-1", 30m, null, "instapay", "  INSTA-980001 \n");
            var p = Payload(op);
            Assert.Equal("instapay", p.GetProperty("method").GetString());
            Assert.Equal("INSTA-980001", p.GetProperty("transfer_ref").GetString());
        }

        [Theory]
        [InlineData("instapay", null)]        // a transfer with no number
        [InlineData("instapay", "12345")]     // too short
        [InlineData("vodafone_cash", "")]     // empty
        [InlineData("cash", "INSTA-980001")]  // a number on a method that has none
        public void A_Reference_The_Server_Would_Refuse_Is_Refused_Here(string method, string reference)
        {
            Assert.Throws<ArgumentException>(() =>
                OutboxPayloads.DebtPayment("c-1", 30m, null, method, reference));
        }

        [Fact]
        public void An_Unknown_Method_Is_Refused()
        {
            // 'card' is a real sale method and NOT a debt-payment method: 953's RPC accepts
            // cash, instapay and vodafone_cash only, so the op must not be able to carry it.
            Assert.Throws<ArgumentException>(() =>
                OutboxPayloads.DebtPayment("c-1", 30m, null, "card", null));
        }

        [Fact]
        public void The_Shared_Rule_Is_The_Same_One_The_Sale_Path_Uses()
        {
            // both paths answer through TransferRefRule, so a reference one accepts cannot
            // be one the other refuses
            Assert.Null(TransferRefRule.Validate("instapay", "INSTA-980001", true));
            Assert.Equal("رقم العملية يجب أن يكون من 6 إلى 64 حرفا",
                TransferRefRule.Validate("instapay", "12345", true));
            Assert.Null(TransferRefRule.Validate("cash", null, false));
            Assert.Equal("المرجع متاح لإنستاباي وفودافون كاش فقط",
                TransferRefRule.Validate("cash", "INSTA-980001", false));
        }
    }
}
