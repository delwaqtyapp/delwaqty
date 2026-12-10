using System;
using System.Collections.Generic;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The rejected-operations panel answers one question per row: who can clear it.
    /// Seven sentences in the app already send the cashier to "تفاصيل المزامنة", so the
    /// answer has to be right for every code, not only the common one. The rule the
    /// tests below pin: a row nobody at the till can clear offers no control at all.
    /// </summary>
    public class RefusalPanelTests
    {
        private static RejectedOp Op(string type, string reason, string kind = PushRejection.KindRefused)
        {
            return new RejectedOp { OpId = "op-1", Type = type, Reason = reason, Kind = kind,
                                     At = new DateTimeOffset(2026, 12, 7, 9, 0, 0, TimeSpan.FromHours(2)) };
        }

        [Theory]
        [InlineData("NON_POSITIVE_QTY")]
        [InlineData("MISSING_CLIENT_PRICE")]
        [InlineData("NEGATIVE_CLIENT_PRICE")]
        [InlineData("NON_FINITE_QTY")]
        [InlineData("NON_FINITE_PRICE")]
        public void A_sale_line_refusal_is_the_cashiers_to_clear(string code)
        {
            var row = RefusalPanel.For(Op("sale", code + ":8f2c"));
            Assert.Equal(RefusalOwner.Cashier, row.Owner);
            Assert.Equal(RefusalOffer.ReenterInvoice, row.Offer);
            Assert.Equal(code, row.Code);
            Assert.Equal("op-1 " + code, row.CopyText);
        }

        [Fact]
        public void The_catalog_price_is_the_owners_and_the_row_offers_nothing()
        {
            // Not terminal on the server side either: the op is still queued and will land
            // by itself once the price is fixed. The only wrong action available to the
            // cashier here is re-ringing a sale that is going to book itself.
            var row = RefusalPanel.For(Op("sale", RefusalPanel.CatalogPriceUnusable));
            Assert.Equal(RefusalOwner.ShopOwner, row.Owner);
            Assert.Equal(RefusalOffer.WaitingForOwner, row.Offer);
        }

        [Fact]
        public void A_void_refused_for_a_return_is_nobodys_and_offers_nothing()
        {
            var row = RefusalPanel.For(Op("sale_void", PushRejection.SaleHasReturns));
            Assert.Equal(RefusalOwner.Nobody, row.Owner);
            Assert.Equal(RefusalOffer.Nothing, row.Offer);
        }

        [Fact]
        public void An_unconfirmed_close_is_not_a_refusal()
        {
            var row = RefusalPanel.For(Op("rpc:daily_close", PushRejection.ShiftNotOpen,
                                          PushRejection.KindUnconfirmed));
            Assert.Equal(RefusalOwner.NotARefusal, row.Owner);
            Assert.Equal(RefusalOffer.CheckShiftLog, row.Offer);
        }

        [Fact]
        public void An_unconfirmed_close_stays_unconfirmed_even_if_the_kind_column_is_missing()
        {
            // Rows written before rejected_kind existed carry NULL, and OutboxStore reads
            // that back as refused. The reason still says what the answer was, so the panel
            // must not turn a close that may have landed into a refusal.
            var row = RefusalPanel.For(Op("rpc:daily_close", PushRejection.ShiftNotOpen, null));
            Assert.Equal(RefusalOwner.NotARefusal, row.Owner);
        }

        [Fact]
        public void An_unknown_code_is_handed_over_rather_than_guessed_at()
        {
            var row = RefusalPanel.For(Op("sale", "SOMETHING_NEW:detail"));
            Assert.Equal(RefusalOwner.Nobody, row.Owner);
            Assert.Equal(RefusalOffer.Nothing, row.Offer);
            Assert.Equal("op-1 SOMETHING_NEW", row.CopyText);
        }

        [Fact]
        public void No_row_nobody_can_clear_ever_offers_a_control()
        {
            // The rule itself, over every code the panel knows plus one it does not.
            var codes = new[]
            {
                PushRejection.SaleHasReturns, PushRejection.ShiftNotOpen,
                "NON_POSITIVE_QTY", "MISSING_CLIENT_PRICE",
                "NEGATIVE_CLIENT_PRICE", "NON_FINITE_QTY",
                "NON_FINITE_PRICE", RefusalPanel.CatalogPriceUnusable,
                "FOREIGN_PRODUCT", "SALE_NOT_FOUND", "SALE_STATE_UNSUPPORTED",
                "COMMISSION_MISSING", "INSURANCE_SHARE_MISMATCH", "PRO_REQUIRED",
                "UNKNOWN_OP", "SOMETHING_NEW",
            };
            foreach (var code in codes)
            {
                foreach (var type in new[] { "sale", "sale_void", "rpc:daily_close" })
                {
                    var row = RefusalPanel.For(Op(type, code));
                    if (row.Owner == RefusalOwner.Nobody)
                        Assert.Equal(RefusalOffer.Nothing, row.Offer);
                    // The owner's row offers no control either: the sale is still queued and
                    // books itself once the price is fixed.
                    if (row.Owner == RefusalOwner.ShopOwner)
                        Assert.Equal(RefusalOffer.WaitingForOwner, row.Offer);
                }
            }
        }

        [Fact]
        public void Rows_come_newest_first()
        {
            var old = Op("sale", "NON_POSITIVE_QTY");
            old.At = new DateTimeOffset(2026, 12, 7, 8, 0, 0, TimeSpan.FromHours(2));
            var fresh = Op("sale", "NON_POSITIVE_QTY");
            fresh.OpId = "op-2";
            fresh.At = new DateTimeOffset(2026, 12, 7, 10, 0, 0, TimeSpan.FromHours(2));
            var rows = RefusalPanel.Build(new List<RejectedOp> { old, fresh });
            Assert.Equal("op-2", rows[0].OpId);
            Assert.Equal(2, rows.Count);
        }

        [Fact]
        public void A_row_with_no_time_does_not_crash_the_order()
        {
            var noTime = Op("sale", "NON_POSITIVE_QTY");
            noTime.At = null;
            var rows = RefusalPanel.Build(new List<RejectedOp> { noTime });
            Assert.Single(rows);
        }

        [Fact]
        public void No_failures_is_reached()
        {
            Assert.Equal(RefusalPanel.FlushState.Reached, RefusalPanel.ClassifyFlush(new List<string>()));
        }

        [Fact]
        public void A_failure_with_no_answer_is_unreachable()
        {
            // SyncEngine records NO_RESULT when the flush produced nothing for the op.
            Assert.Equal(RefusalPanel.FlushState.Unreachable, RefusalPanel.ClassifyFlush(new[] { "NO_RESULT" }));
            Assert.Equal(RefusalPanel.FlushState.Unreachable,
                         RefusalPanel.ClassifyFlush(new[] { "No such host is known" }));
        }

        [Theory]
        [InlineData("DEVICE_REQUIRED")]
        [InlineData("CUSTOMER_UNRESOLVED")]
        [InlineData("FOREIGN_PRODUCT")]
        public void A_code_the_server_returns_is_a_refusal_of_the_batch(string code)
        {
            Assert.Equal(RefusalPanel.FlushState.RefusedByServer, RefusalPanel.ClassifyFlush(new[] { code }));
        }

        [Fact]
        public void A_server_answer_wins_over_a_network_failure_in_the_same_flush()
        {
            // Both happened; the server did answer, so retrying alone will not clear it.
            Assert.Equal(RefusalPanel.FlushState.RefusedByServer,
                         RefusalPanel.ClassifyFlush(new[] { "NO_RESULT", "CUSTOMER_UNRESOLVED" }));
        }
    }
}
