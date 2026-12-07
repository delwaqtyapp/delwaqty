using System;
using System.IO;
using System.Text;
using Delwaqty.Pos.Core.Protection;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Staff;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The receipt names who sold: a title by role then the person (owner مدير,
    /// branch manager مشرف, shop floor أستاذ), the till it was rung on, and the
    /// owner's footer line. Owner decision, 2026-12-03.
    /// </summary>
    public class ReceiptSellerTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "seller-" + Guid.NewGuid());
        public ReceiptSellerTests() { Directory.CreateDirectory(_dir); }
        public void Dispose() { try { Directory.Delete(_dir, true); } catch { } }

        private static SaleBuilder Sale()
        {
            var s = new SaleBuilder();
            s.AddLine(new SaleLine { Name = "أرز", Qty = 1, UnitPrice = 20 });
            s.AddPayment("cash", 20);
            s.Close();
            return s;
        }

        private static ReceiptBuilder.Context Ctx()
        {
            return new ReceiptBuilder.Context
            {
                StoreName = "ماركت الشفاء",
                SaleId = "ab12",
                When = new DateTimeOffset(2026, 12, 3, 18, 5, 0, TimeSpan.Zero),
            };
        }

        [Fact]
        public void Owner_Prints_As_Manager()
        {
            Assert.Equal("مدير", SellerLabel.TitleFor(true, null));
            Assert.Equal("مدير", SellerLabel.TitleFor(true, "branch_manager"));   // owner wins
            Assert.Equal("مشرف", SellerLabel.TitleFor(false, "branch_manager"));
            Assert.Equal("أستاذ", SellerLabel.TitleFor(false, "cashier"));
            Assert.Equal("أستاذ", SellerLabel.TitleFor(false, "kitchen"));
            Assert.Equal("أستاذ", SellerLabel.TitleFor(false, "something_new"));
            Assert.Equal("أستاذ", SellerLabel.TitleFor(false, null));
        }

        [Fact]
        public void Compose_Never_Leaves_A_Dangling_Space()
        {
            Assert.Equal("مدير محمد", SellerLabel.Compose("مدير", "محمد"));
            Assert.Equal("مدير", SellerLabel.Compose("مدير", "   "));
            Assert.Equal("محمد", SellerLabel.Compose(null, "محمد"));
            Assert.Equal("", SellerLabel.Compose(null, null));
            Assert.Null(SellerLabel.Format(null, null));
            Assert.Equal("البائع: مشرف سارة", SellerLabel.Format("مشرف", "سارة"));
        }

        [Fact]
        public void Receipt_Shows_Seller_Device_And_Footer()
        {
            var ctx = Ctx();
            ctx.SellerTitle = SellerLabel.TitleFor(true, null);
            ctx.SellerName = "محمد";
            ctx.DeviceName = "كاشير 1";
            var text = ReceiptBuilder.Build(ctx, Sale());

            Assert.Contains("البائع: مدير محمد", text);
            Assert.Contains("الجهاز: كاشير 1", text);
            Assert.Contains("تم بواسطة كاشير دلوقتي", text);
            Assert.Contains("شكراً لتعاملكم معنا", text);
            // Above the date, as the owner asked.
            Assert.True(text.IndexOf("البائع:", StringComparison.Ordinal) < text.IndexOf("2026/12/03", StringComparison.Ordinal));
        }

        [Fact]
        public void Receipt_Leaves_The_Seller_And_Device_Lines_Out_When_Unknown()
        {
            var text = ReceiptBuilder.Build(Ctx(), Sale());
            Assert.DoesNotContain("البائع:", text);
            Assert.DoesNotContain("الجهاز:", text);
            Assert.Contains("تم بواسطة كاشير دلوقتي", text);   // the footer is always there
            Assert.Contains("للدعم والشراء: 01555570885", text);
        }

        [Fact]
        public void Device_Credential_Keeps_The_Till_Name()
        {
            var path = Path.Combine(_dir, "device.cred");
            var p = TestProtector.New();
            DeviceCredentialStore.Save(path, new DeviceCredential { DeviceId = "d-1", Secret = "s3cret", Name = "كاشير 1" }, p);
            var back = DeviceCredentialStore.Load(path, p, out var unreadable);
            Assert.False(unreadable);
            Assert.Equal("d-1", back.DeviceId);
            Assert.Equal("s3cret", back.Secret);
            Assert.Equal("كاشير 1", back.Name);
        }

        [Fact]
        public void Credential_Without_A_Name_Still_Loads()
        {
            // A credential written before the name was stored: id and secret only.
            Directory.CreateDirectory(_dir);
            var path = Path.Combine(_dir, "device.cred");
            var p = TestProtector.New();
            var legacy = "DP2:" + Convert.ToBase64String(p.Protect(Encoding.UTF8.GetBytes("d-1\ns3cret")));
            File.WriteAllText(path, legacy);

            var back = DeviceCredentialStore.Load(path, p, out var unreadable);
            Assert.False(unreadable);
            Assert.Equal("d-1", back.DeviceId);
            Assert.Equal("s3cret", back.Secret);
            Assert.Null(back.Name);
        }
    }
}
