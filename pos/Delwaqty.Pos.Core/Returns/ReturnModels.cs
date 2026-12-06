using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text.Json;

namespace Delwaqty.Pos.Core.Returns
{
    /// <summary>
    /// What the server says about returns (856). Every amount here is a figure the server
    /// computed and sent back: the till parses and prints them, it adds nothing up.
    /// </summary>
    public sealed class ReturnLine
    {
        public int LineIndex;
        public string Name;
        public bool IsWeightBased;
        public decimal Qty;
        public decimal NetTotal;
        public decimal ReturnedQty;
        public decimal RefundableQty;
        public decimal Amount;      // on a return result: the refund for this line
    }

    public sealed class ReturnHistoryRow
    {
        public string ReturnId;
        public long Number;
        public string Kind;          // return | return_undo
        public decimal TotalRefund;
        public decimal RefundCash;
        public decimal RefundDebt;
        public decimal RefundOther;
        public string CreatedAt;
        public string Reason;
        public bool Undoable;
        public readonly List<string> FlagMessages = new List<string>();
    }

    public sealed class ReturnableSale
    {
        public bool Ok;
        public string Code;
        public string SaleId;
        public string Status;
        public decimal TotalAmount;
        public decimal ReturnedTotal;
        public readonly List<ReturnLine> Lines = new List<ReturnLine>();
        public readonly List<ReturnHistoryRow> Returns = new List<ReturnHistoryRow>();

        public static ReturnableSale Parse(string json)
        {
            var r = new ReturnableSale();
            using (var doc = JsonDocument.Parse(json))
            {
                var root = doc.RootElement;
                r.Ok = ReturnJson.Bool(root, "ok");
                r.Code = ReturnJson.Str(root, "code");
                r.SaleId = ReturnJson.Str(root, "sale_id");
                r.Status = ReturnJson.Str(root, "status");
                r.TotalAmount = ReturnJson.Dec(root, "total_amount");
                r.ReturnedTotal = ReturnJson.Dec(root, "returned_total");
                if (root.TryGetProperty("lines", out var lines) && lines.ValueKind == JsonValueKind.Array)
                    foreach (var el in lines.EnumerateArray()) r.Lines.Add(ReturnJson.Line(el));
                if (root.TryGetProperty("returns", out var rets) && rets.ValueKind == JsonValueKind.Array)
                    foreach (var el in rets.EnumerateArray()) r.Returns.Add(ReturnJson.History(el));
            }
            return r;
        }
    }

    /// <summary>The answer to a return (or an undo). Ok=false carries a Code for ReturnMessages.</summary>
    public sealed class ReturnResult
    {
        public bool Ok;
        public string Code;
        public bool Duplicate;
        public int? LineIndex;
        public decimal? RefundableQty;
        public string ReturnId;
        public long Number;
        public string SaleId;
        public string ShopName;
        public string SaleCreatedAt;
        public string CreatedAt;
        public string Reason;
        public decimal TotalRefund;
        public decimal RefundCash;
        public decimal RefundDebt;
        public decimal RefundOther;
        public decimal ReturnedTotal;
        public decimal SaleTotal;
        public bool CommissionFlag;
        /// <summary>1015: at least one line came back as goods with no money.</summary>
        public bool ZeroValue;
        public readonly List<ReturnLine> Lines = new List<ReturnLine>();

        public static ReturnResult Parse(string json)
        {
            var r = new ReturnResult();
            using (var doc = JsonDocument.Parse(json))
            {
                var root = doc.RootElement;
                r.Ok = ReturnJson.Bool(root, "ok");
                r.Code = ReturnJson.Str(root, "code");
                r.Duplicate = ReturnJson.Bool(root, "duplicate");
                if (root.TryGetProperty("line_index", out var li) && li.ValueKind == JsonValueKind.Number)
                    r.LineIndex = li.GetInt32();
                if (root.TryGetProperty("refundable_qty", out var rq) && rq.ValueKind == JsonValueKind.Number)
                    r.RefundableQty = rq.GetDecimal();
                r.ReturnId = ReturnJson.Str(root, "return_id");
                r.Number = (long)ReturnJson.Dec(root, "number");
                r.SaleId = ReturnJson.Str(root, "sale_id");
                r.ShopName = ReturnJson.Str(root, "shop_name");
                r.SaleCreatedAt = ReturnJson.Str(root, "sale_created_at");
                r.CreatedAt = ReturnJson.Str(root, "created_at");
                r.Reason = ReturnJson.Str(root, "reason");
                r.TotalRefund = ReturnJson.Dec(root, "total_refund");
                r.RefundCash = ReturnJson.Dec(root, "refund_cash");
                r.RefundDebt = ReturnJson.Dec(root, "refund_debt");
                r.RefundOther = ReturnJson.Dec(root, "refund_other");
                r.ReturnedTotal = ReturnJson.Dec(root, "returned_total");
                r.SaleTotal = ReturnJson.Dec(root, "sale_total");
                r.CommissionFlag = ReturnJson.Bool(root, "commission_flag");
                r.ZeroValue = ReturnJson.Bool(root, "zero_value");
                if (root.TryGetProperty("lines", out var lines) && lines.ValueKind == JsonValueKind.Array)
                    foreach (var el in lines.EnumerateArray()) r.Lines.Add(ReturnJson.Line(el));
            }
            return r;
        }
    }

    public sealed class ReturnsList
    {
        public bool Ok;
        /// <summary>Cash handed back out of the open shift's drawer so far, as the server sums it.</summary>
        public decimal OpenShiftCashReturned;
        public readonly List<ReturnHistoryRow> Rows = new List<ReturnHistoryRow>();

        public static ReturnsList Parse(string json)
        {
            var r = new ReturnsList();
            using (var doc = JsonDocument.Parse(json))
            {
                var root = doc.RootElement;
                r.Ok = ReturnJson.Bool(root, "ok");
                r.OpenShiftCashReturned = ReturnJson.Dec(root, "open_shift_cash_returned");
                if (root.TryGetProperty("returns", out var rets) && rets.ValueKind == JsonValueKind.Array)
                    foreach (var el in rets.EnumerateArray()) r.Rows.Add(ReturnJson.History(el));
            }
            return r;
        }
    }

    internal static class ReturnJson
    {
        public static string Str(JsonElement el, string name)
        {
            return el.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
        }

        public static bool Bool(JsonElement el, string name)
        {
            return el.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.True;
        }

        public static decimal Dec(JsonElement el, string name)
        {
            if (!el.TryGetProperty(name, out var v)) return 0m;
            if (v.ValueKind == JsonValueKind.Number && v.TryGetDecimal(out var d)) return d;
            if (v.ValueKind == JsonValueKind.String &&
                decimal.TryParse(v.GetString(), NumberStyles.Number, CultureInfo.InvariantCulture, out var s)) return s;
            return 0m;
        }

        public static ReturnLine Line(JsonElement el)
        {
            return new ReturnLine
            {
                LineIndex = (int)Dec(el, "line_index"),
                Name = Str(el, "name"),
                IsWeightBased = Bool(el, "is_weight_based"),
                Qty = Dec(el, "qty"),
                NetTotal = Dec(el, "net_total"),
                ReturnedQty = Dec(el, "returned_qty"),
                RefundableQty = Dec(el, "refundable_qty"),
                Amount = Dec(el, "amount"),
            };
        }

        public static ReturnHistoryRow History(JsonElement el)
        {
            var h = new ReturnHistoryRow
            {
                ReturnId = Str(el, "return_id"),
                Number = (long)Dec(el, "number"),
                Kind = Str(el, "kind"),
                TotalRefund = Dec(el, "total_refund"),
                RefundCash = Dec(el, "refund_cash"),
                RefundDebt = Dec(el, "refund_debt"),
                RefundOther = Dec(el, "refund_other"),
                CreatedAt = Str(el, "created_at"),
                Reason = Str(el, "reason"),
                Undoable = Bool(el, "undoable"),
            };
            if (el.TryGetProperty("flags", out var flags) && flags.ValueKind == JsonValueKind.Array)
                foreach (var f in flags.EnumerateArray())
                {
                    // A flag whose return was undone no longer applies.
                    if (f.TryGetProperty("undone_at", out var u) && u.ValueKind == JsonValueKind.String) continue;
                    var m = Str(f, "message_ar");
                    if (!string.IsNullOrEmpty(m)) h.FlagMessages.Add(m);
                }
            return h;
        }
    }
}
