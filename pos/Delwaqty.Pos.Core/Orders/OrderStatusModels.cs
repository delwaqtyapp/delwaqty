using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;
using System.Text.Json;

namespace Delwaqty.Pos.Core.Orders
{
    /// <summary>
    /// What the server says about platform orders at the till (1375). The
    /// server owns every status: the till renders what it is told and asks
    /// for transitions, it never decides one locally.
    /// </summary>
    public sealed class CashierOrder
    {
        public string Id;
        public string Status;
        public string DispatchStatus;
        public decimal TotalAmount;
        public decimal DeliveryFee;
        public string PaymentMethod;
        public string PaymentStatus;
        public int ItemCount;
        public string ItemsSummary;
        public string RecipientName;
        public string DriverId;
        public string DriverName;
        public string RideId;
        public string RideStatus;
        public string CreatedAt;
        public string UpdatedAt;

        /// <summary>The till may offer "start preparing" only before the kitchen step.</summary>
        public bool CanStartPreparing
        {
            get { return Status == "pending" || Status == "confirmed"; }
        }

        /// <summary>The till may offer the captain QR scan only with an assigned captain and food on the counter.</summary>
        public bool CanStartDelivery
        {
            get
            {
                return (Status == "preparing" || Status == "ready")
                    && !string.IsNullOrEmpty(DriverId)
                    && (RideStatus == "matched" || RideStatus == "arrived");
            }
        }
    }

    public sealed class CashierOrdersList
    {
        public bool Ok;
        public string Code;
        public int PendingCount;
        public readonly List<CashierOrder> Orders = new List<CashierOrder>();

        public static CashierOrdersList Parse(string json)
        {
            var r = new CashierOrdersList();
            using (var doc = JsonDocument.Parse(json))
            {
                var root = doc.RootElement;
                r.Ok = OrderJson.Bool(root, "ok");
                r.Code = OrderJson.Str(root, "code");
                r.PendingCount = OrderJson.Int(root, "pending_count");
                if (root.TryGetProperty("orders", out var orders) && orders.ValueKind == JsonValueKind.Array)
                    foreach (var el in orders.EnumerateArray()) r.Orders.Add(OrderJson.Order(el));
            }
            return r;
        }
    }

    /// <summary>The answer to a status action. Ok=false carries a Code for OrderStatusMessages.</summary>
    public sealed class OrderActionResult
    {
        public bool Ok;
        public string Code;
        public string Status;
        public bool Already;

        public static OrderActionResult Parse(string json)
        {
            var r = new OrderActionResult();
            using (var doc = JsonDocument.Parse(json))
            {
                var root = doc.RootElement;
                r.Ok = OrderJson.Bool(root, "ok");
                r.Code = OrderJson.Str(root, "code");
                r.Status = OrderJson.Str(root, "status");
                r.Already = OrderJson.Bool(root, "already");
            }
            return r;
        }
    }

    internal static class OrderJson
    {
        public static string Str(JsonElement el, string name)
        {
            return el.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
        }

        public static bool Bool(JsonElement el, string name)
        {
            return el.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.True;
        }

        public static int Int(JsonElement el, string name)
        {
            return el.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.Number && v.TryGetInt32(out var n) ? n : 0;
        }

        public static decimal Dec(JsonElement el, string name)
        {
            return el.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.Number && v.TryGetDecimal(out var d) ? d : 0m;
        }

        public static CashierOrder Order(JsonElement el)
        {
            var o = new CashierOrder
            {
                Id = Str(el, "id"),
                Status = Str(el, "status"),
                DispatchStatus = Str(el, "dispatch_status"),
                TotalAmount = Dec(el, "total_amount"),
                DeliveryFee = Dec(el, "delivery_fee"),
                PaymentMethod = Str(el, "payment_method"),
                PaymentStatus = Str(el, "payment_status"),
                ItemCount = Int(el, "item_count"),
                RecipientName = Str(el, "recipient_name"),
                DriverId = Str(el, "driver_id"),
                DriverName = Str(el, "driver_name"),
                RideId = Str(el, "ride_id"),
                RideStatus = Str(el, "ride_status"),
                CreatedAt = Str(el, "created_at"),
                UpdatedAt = Str(el, "updated_at"),
            };
            o.ItemsSummary = SummarizeItems(el);
            return o;
        }

        /// <summary>Display text only: "name ×qty" per line, from the server's items array as sent.</summary>
        private static string SummarizeItems(JsonElement el)
        {
            if (!el.TryGetProperty("items", out var items) || items.ValueKind != JsonValueKind.Array)
                return "";
            var sb = new StringBuilder();
            foreach (var item in items.EnumerateArray())
            {
                if (item.ValueKind != JsonValueKind.Object) continue;
                var name = Str(item, "name") ?? Str(item, "product_name") ?? "صنف";
                var qty = Dec(item, "quantity");
                if (qty == 0m) qty = Dec(item, "qty");
                if (sb.Length > 0) sb.Append("، ");
                sb.Append(name);
                if (qty > 0m) sb.Append(" ×").Append(qty.ToString("0.###", CultureInfo.InvariantCulture));
            }
            return sb.ToString();
        }
    }

    /// <summary>Arabic texts for order statuses and every way the server can refuse a status action (1375).</summary>
    public static class OrderStatusMessages
    {
        public const string NoConnection =
            "حالة الأوردر بتتغير على الخادم بس، فالإجراء ده يحتاج اتصالاً بالإنترنت. اتصل ثم أعد المحاولة. لم يُسجَّل شيء.";

        public static string StatusLabel(string status)
        {
            switch (status)
            {
                case "pending": return "تم استلام الطلب";
                case "confirmed": return "تم التأكيد";
                case "preparing": return "جارى التجهيز";
                case "ready": return "جاهز للتسليم";
                case "delivering": return "خرج للتوصيل";
                case "delivered": return "تم التوصيل";
                case "cancelled": return "ملغي";
                default: return status ?? "";
            }
        }

        public static string Arabic(string code)
        {
            switch (code)
            {
                case "NOT_FOUND":
                    return "الأوردر ده مش موجود عند المحل ده. حدّث القائمة وحاول تاني. لم يُسجَّل شيء.";
                case "INVALID_TRANSITION":
                    return "الأوردر مش في الحالة اللي ينفع يبدأ تجهيز منها دلوقتي. حدّث القائمة وشوف حالته الحالية. لم يُسجَّل شيء.";
                case "ORDER_NOT_READY":
                    return "الأوردر لسه مش جاهز يخرج للتوصيل. جهّزه الأول وبعدين امسح QR الكابتن. لم يُسجَّل شيء.";
                case "TOKEN_INVALID":
                    return "الـQR اللي اتمسح مش صحيح. خلي الكابتن يعرض QR جديد وامسحه تاني. لم يُسجَّل شيء.";
                case "TOKEN_USED":
                    return "الـQR ده اتستخدم قبل كده، فالتوصيل بدأ فعلاً أو اتسجل. حدّث القائمة وشوف حالة الأوردر. لم يُسجَّل شيء جديد.";
                case "TOKEN_EXPIRED":
                    return "الـQR ده انتهت صلاحيته. خلي الكابتن يعرض QR جديد وامسحه على طول. لم يُسجَّل شيء.";
                case "TOKEN_ORDER_MISMATCH":
                    return "الـQR ده بتاع أوردر تاني. اختر الأوردر الصح وامسح QR الكابتن بتاعه. لم يُسجَّل شيء.";
                case "CAPTAIN_MISMATCH":
                    return "الكابتن صاحب الـQR مش هو الكابتن المعيّن للأوردر ده. لم يُسجَّل شيء.";
                case "CAPTAIN_NOT_OPERATIONAL":
                    return "الكابتن ده موقوف حالياً وماينفعش يبدأ توصيل. الأوردر لسه عند المحل، والـQR لسه صالح لو الكابتن رجع. لم يُسجَّل شيء.";
                case "RIDE_NOT_READY":
                    return "رحلة الكابتن مش جاهزة تبدأ دلوقتي. استنى الكابتن يوصل ويأكد وصوله، وبعدين امسح الـQR. لم يُسجَّل شيء.";
                case "PRICE_NOT_AGREED":
                    return "الكابتن لسه ماوافقش على سعر التوصيل اللي اقترحته. استنى موافقته وبعدين امسح الـQR. لم يُسجَّل شيء.";
                case "NOT_ALLOWED":
                    return "الحساب أو الجهاز ده مالوش صلاحية إدارة الأوردرات في المحل ده. لم يُسجَّل شيء.";
                default:
                    return "الخادم رفض الإجراء. لم يُسجَّل شيء، وحالة الأوردر زي ما هي.";
            }
        }
    }
}
