using System;
using System.Collections.Generic;
using Delwaqty.Pos.Core.Returns;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class ReturnsTests
    {
        private const string Ok =
            "{\"ok\":true,\"return_id\":\"r-1\",\"number\":7,\"sale_id\":\"s-1\",\"shop_name\":\"بقالة النور\"," +
            "\"reason\":\"عيب في الصنف\",\"total_refund\":44.22,\"refund_cash\":20.00,\"refund_debt\":14.22,\"refund_other\":10.00," +
            "\"returned_total\":44.22,\"sale_total\":44.22,\"commission_flag\":true," +
            "\"lines\":[{\"line_index\":0,\"name\":\"شاي\",\"qty\":5,\"amount\":15.25},{\"line_index\":1,\"name\":\"سكر\",\"qty\":3,\"amount\":21.35}]}";

        [Fact]
        public void Result_Parses_The_Servers_Figures_Without_Adding_Anything()
        {
            var r = ReturnResult.Parse(Ok);
            Assert.True(r.Ok);
            Assert.Equal(7, r.Number);
            Assert.Equal(44.22m, r.TotalRefund);
            Assert.Equal(20.00m, r.RefundCash);
            Assert.Equal(14.22m, r.RefundDebt);
            Assert.Equal(10.00m, r.RefundOther);
            Assert.True(r.CommissionFlag);
            Assert.Equal(2, r.Lines.Count);
            Assert.Equal(21.35m, r.Lines[1].Amount);
        }

        [Fact]
        public void Refusal_Parses_Code_And_Refundable_Qty()
        {
            var r = ReturnResult.Parse("{\"ok\":false,\"code\":\"QTY_EXCEEDS_REFUNDABLE\",\"line_index\":2,\"refundable_qty\":4}");
            Assert.False(r.Ok);
            Assert.Equal("QTY_EXCEEDS_REFUNDABLE", r.Code);
            Assert.Equal(2, r.LineIndex);
            Assert.Equal(4m, r.RefundableQty);
            Assert.Contains("4", ReturnMessages.Arabic(r.Code, r.RefundableQty));
        }

        [Fact]
        public void Every_Server_Code_Has_A_Readable_Arabic_Message_And_Unknown_Codes_Still_Say_Nothing_Was_Written()
        {
            var codes = new[] { "SALE_NOT_FOUND", "SALE_VOIDED", "NOTHING_TO_RETURN", "INVALID_QTY", "DUPLICATE_LINE",
                "LINE_NOT_FOUND", "QTY_EXCEEDS_REFUNDABLE", "ZERO_VALUE", "ZERO_VALUE_LINE", "ZERO_VALUE_NOT_ZERO",
                "NO_OPEN_SHIFT", "MERCHANT_SUSPENDED", "RETURN_NOT_FOUND", "ALREADY_UNDONE", "UNDO_SHIFT_CLOSED" };
            foreach (var c in codes)
            {
                var m = ReturnMessages.Arabic(c);
                Assert.False(string.IsNullOrWhiteSpace(m));
                Assert.DoesNotContain(c, m);          // a status code is never the message
                Assert.Matches("[\u0621-\u064A]", m);   // it is Arabic
            }
            var unknown = ReturnMessages.Arabic("SOMETHING_NEW");
            Assert.Contains("لم يُسجَّل شيء", unknown);
            Assert.Contains("بعد تقفيل", ReturnMessages.Arabic("UNDO_SHIFT_CLOSED"));
            Assert.Contains("اتصالاً", ReturnMessages.NoConnection);
        }

        [Fact]
        public void Qty_Reader_Reads_Arabic_Digits_And_Rejects_Zero_And_Junk()
        {
            // Restored, not new: this test existed before the culture fix and was rewritten
            // without its Arabic cases, which is how a parser that refuses ١٢٫٥ reached a review
            // looking green. Our merchants type on Arabic keyboards; a figure in Arabic-Indic
            // digits is a figure, not a slip.
            string q, why;
            Assert.True(ReturnMessages.TryParseQty("\u0662", out q, out why)); Assert.Equal("2", q);
            Assert.True(ReturnMessages.TryParseQty("\u0661\u066B\u0665", out q, out why)); Assert.Equal("1.5", q);
            Assert.True(ReturnMessages.TryParseQty(" 3 ", out q, out why)); Assert.Equal("3", q);
            // Arabic digits with a Latin comma: still one separator, still 12.5.
            Assert.True(ReturnMessages.TryParseQty("\u0661\u0662,\u0665", out q, out why));
            Assert.Equal(12.5m, decimal.Parse(q, System.Globalization.CultureInfo.InvariantCulture));
            // And the ambiguous shape is refused in Arabic digits too, with the message naming
            // both readings - the refusal is not a property of the digit set.
            Assert.False(ReturnMessages.TryParseQty("\u0661,\u0662\u0663\u0664", out q, out why));
            Assert.Contains("1234", why);
            Assert.Contains("1.234", why);
            Assert.False(ReturnMessages.TryParseQty("0", out q, out why));
            Assert.False(ReturnMessages.TryParseQty("", out q, out why));
            Assert.False(ReturnMessages.TryParseQty("-1", out q, out why));
            Assert.False(ReturnMessages.TryParseQty("abc", out q, out why));
        }

        [Fact]
        public void Qty_Reader_Rejects_Zero_And_Junk()
        {
            string q, why;
            Assert.True(ReturnMessages.TryParseQty(" 3 ", out q, out why)); Assert.Equal("3", q);
            // The value, not the scale: a decimal keeps the scale it was parsed with, so "2.50"
            // comes back as "2.50". Both are valid invariant numbers and the column is numeric,
            // so pinning the digits would be asserting a formatting choice rather than the rule.
            Assert.True(ReturnMessages.TryParseQty("2.50", out q, out why));
            Assert.Equal(2.5m, decimal.Parse(q, System.Globalization.CultureInfo.InvariantCulture));
            Assert.DoesNotContain(",", q);
            Assert.False(ReturnMessages.TryParseQty("0", out q, out why));
            Assert.False(ReturnMessages.TryParseQty("", out q, out why));
            Assert.False(ReturnMessages.TryParseQty("-1", out q, out why));
            Assert.False(ReturnMessages.TryParseQty("abc", out q, out why));
            // Inverted, not deleted: these two asserted the refusal of Arabic-Indic digits, which
            // was the regression. The suite is the same size and now says what the till does.
            Assert.True(ReturnMessages.TryParseQty("\u0662", out q, out why)); Assert.Equal("2", q);
            Assert.True(ReturnMessages.TryParseQty("\u0661\u066B\u0665", out q, out why)); Assert.Equal("1.5", q);
        }

        [Fact]
        public void The_Returns_Box_Refuses_An_Ambiguous_Quantity_And_Says_Why()
        {
            // The refund screen is the one place the number is money leaving the drawer, and it
            // used to ACCEPT 1,234 as 1.234 with no message: its own normaliser mapped the comma
            // to a dot before parsing, so the parser never saw an ambiguity to refuse. It asks the
            // sale parser now, so the figure is refused here for the same reason it is refused
            // there, and the reason comes back with it.
            string q, why;
            Assert.False(ReturnMessages.TryParseQty("1,234", out q, out why), "1,234 was accepted as a refund quantity");
            Assert.False(string.IsNullOrEmpty(why), "refused without saying which number it read");
            Assert.Contains("1.234", why);
            Assert.Contains("1234", why);
            Assert.False(ReturnMessages.TryParseQty("1.234", out q, out why));

            // A leading zero settles it, so a weighed return still goes through - and the text
            // handed to the JSON number is invariant, never what he typed.
            Assert.True(ReturnMessages.TryParseQty("0,125", out q, out why));
            Assert.Equal("0.125", q);
            Assert.DoesNotContain(",", q);
        }

        [Fact]
        public void Receipt_Is_Its_Own_Document_With_The_Split_In_Customer_Terms()
        {
            var r = ReturnResult.Parse(Ok);
            var text = ReturnReceiptBuilder.Build("بقالة النور", "0100", null, "ab12cd34", new DateTimeOffset(2026, 12, 5, 12, 0, 0, TimeSpan.Zero), r);
            Assert.Contains("إيصال مرتجع", text);
            Assert.DoesNotContain("فاتورة بيع", text);
            Assert.Contains("#م-7", text);
            Assert.Contains("عن الفاتورة رقم: #ab12cd34", text);
            Assert.Contains("نقداً من الدرج", text);
            Assert.Contains("خصماً من مديونية العميل", text);
            Assert.Contains("يُرد خارج الدرج بنفس طريقة الدفع", text);
            Assert.Contains("44.22", text);
            Assert.Contains("14.22", text);
            Assert.DoesNotContain("-44.22", text);       // not a sale receipt with a minus
            Assert.Contains("عيب في الصنف", text);
        }

        [Fact]
        public void Receipt_Leaves_Out_A_Split_Part_That_Is_Zero()
        {
            var r = ReturnResult.Parse(
                "{\"ok\":true,\"number\":1,\"total_refund\":10,\"refund_cash\":10,\"refund_debt\":0,\"refund_other\":0," +
                "\"lines\":[{\"line_index\":0,\"name\":\"x\",\"qty\":1,\"amount\":10}]}");
            var text = ReturnReceiptBuilder.Build("s", null, null, null, DateTimeOffset.UtcNow, r);
            Assert.Contains("نقداً من الدرج", text);
            Assert.DoesNotContain("مديونية", text);
            Assert.DoesNotContain("خارج الدرج", text);
        }

        [Fact]
        public void Returnable_And_List_Parse_And_Hide_A_Flag_Whose_Return_Was_Undone()
        {
            var s = ReturnableSale.Parse("{\"ok\":true,\"sale_id\":\"s\",\"total_amount\":100,\"returned_total\":10," +
                "\"lines\":[{\"line_index\":0,\"name\":\"a\",\"qty\":4,\"returned_qty\":1,\"refundable_qty\":3,\"net_total\":100,\"is_weight_based\":false}]," +
                "\"returns\":[{\"return_id\":\"r\",\"number\":1,\"kind\":\"return\",\"total_refund\":10,\"undoable\":true}]}");
            Assert.Equal(3m, s.Lines[0].RefundableQty);
            Assert.True(s.Returns[0].Undoable);
            var l = ReturnsList.Parse("{\"ok\":true,\"open_shift_cash_returned\":12.5,\"returns\":[" +
                "{\"return_id\":\"a\",\"number\":2,\"kind\":\"return\",\"total_refund\":5,\"flags\":[{\"kind\":\"commission_settled\",\"message_ar\":\"رسالة\",\"undone_at\":null}]}," +
                "{\"return_id\":\"b\",\"number\":1,\"kind\":\"return\",\"total_refund\":5,\"flags\":[{\"kind\":\"commission_settled\",\"message_ar\":\"قديمة\",\"undone_at\":\"2026-12-05T10:00:00Z\"}]}]}");
            Assert.Equal(12.5m, l.OpenShiftCashReturned);
            Assert.Single(l.Rows[0].FlagMessages);
            Assert.Empty(l.Rows[1].FlagMessages);
        }

        // ---- 999: a line whose money rounds to zero still has goods to give back ----

        [Fact]
        public void Lines_Json_Carries_Zero_Value_Only_On_The_Line_The_Cashier_Confirmed()
        {
            var picks = new List<ReturnPick>
            {
                new ReturnPick { LineIndex = 0, Name = "shai", RefundableQty = 3m, Qty = "3" },
                new ReturnPick { LineIndex = 1, Name = "sukkar", RefundableQty = 0.003m, Qty = "0.003", ZeroValue = true },
            };
            Assert.Equal("[{\"line_index\":0,\"qty\":3},{\"line_index\":1,\"qty\":0.003,\"zero_value\":true}]",
                ReturnLines.Json(picks));
            // and a picked line that was never confirmed carries no flag at all
            picks[1].ZeroValue = false;
            Assert.DoesNotContain("zero_value", ReturnLines.Json(picks));
        }

        [Fact]
        public void Lines_Qty_Text_Is_Invariant_And_Keeps_Three_Decimals()
        {
            Assert.Equal("3", ReturnLines.QtyText(3m));
            Assert.Equal("1.5", ReturnLines.QtyText(1.5m));
            Assert.Equal("0.003", ReturnLines.QtyText(0.003m));
        }

        [Fact]
        public void Zero_Value_Messages_Name_The_Line_And_Say_What_Happens_To_The_Goods()
        {
            var code = ReturnMessages.Arabic("ZERO_VALUE_LINE", 2m);
            Assert.Contains("2", code);
            Assert.Contains("الكمية كلها", code);
            Assert.Contains("لم يُسجَّل شيء", ReturnMessages.Arabic("ZERO_VALUE_NOT_ZERO"));

            var full = ReturnMessages.FullLineOffer("sukkar", 2m);
            Assert.Contains("sukkar", full);
            Assert.Contains("2", full);
            Assert.Contains("ترجيع الكمية كلها", full);

            var zero = ReturnMessages.ZeroValueOffer("sukkar", 2m);
            Assert.Contains("sukkar", zero);
            Assert.Contains("بدون مبلغ", zero);
            Assert.Contains("ترجع للمخزون", zero);
            Assert.Contains("لم يُسجَّل شيء", ReturnMessages.NothingWritten);
        }

        [Fact]
        public void Receipt_For_A_Return_With_No_Money_Says_The_Goods_Came_Back_And_Nothing_Was_Paid()
        {
            var r = ReturnResult.Parse(
                "{\"ok\":true,\"number\":9,\"total_refund\":0,\"refund_cash\":0,\"refund_debt\":0,\"refund_other\":0," +
                "\"zero_value\":true,\"lines\":[{\"line_index\":0,\"name\":\"sukkar\",\"qty\":2,\"amount\":0,\"zero_value\":true}]}");
            Assert.True(r.ZeroValue);
            var text = ReturnReceiptBuilder.Build("s", null, null, "ab12", DateTimeOffset.UtcNow, r);
            Assert.Contains("بدون مبلغ", text);
            Assert.Contains("رجعت للمخزون", text);
            Assert.DoesNotContain("تم رد المبلغ كالتالي", text);
            Assert.Contains("#م-9", text);
        }
    }
}
