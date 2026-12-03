using Delwaqty.Pos.Core.Sales;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class ReceiptHeaderTests
    {
        [Theory]
        [InlineData(null, false, HeaderKind.Delwaqty)]
        [InlineData(null, true, HeaderKind.Own)]          // auto: a shop with a logo keeps it
        [InlineData("", true, HeaderKind.Own)]
        [InlineData("banner", true, HeaderKind.Own)]
        [InlineData("delwaqty", true, HeaderKind.Delwaqty)]   // an explicit choice wins over the logo
        [InlineData("delwaqty", false, HeaderKind.Delwaqty)]
        [InlineData("own", true, HeaderKind.Own)]
        [InlineData(" OWN ", true, HeaderKind.Own)]
        [InlineData("own", false, HeaderKind.Delwaqty)]   // nothing uploaded: the default
        [InlineData("none", false, HeaderKind.None)]
        [InlineData("none", true, HeaderKind.None)]       // none never falls back to a logo
        public void The_Header_Follows_The_Merchants_Choice(string mode, bool ownFile, HeaderKind expected)
        {
            Assert.Equal(expected, ReceiptHeader.Resolve(mode, ownFile));
        }

        [Theory]
        [InlineData(null, true, "own")]        // auto with a logo: Save must not drop it
        [InlineData(null, false, "delwaqty")]
        [InlineData("", true, "own")]
        [InlineData("delwaqty", true, "delwaqty")]
        [InlineData("none", true, "none")]
        [InlineData("own", false, "own")]
        public void The_Dialog_Preselects_What_The_Receipt_Really_Prints(string mode, bool hasLogo, string expected)
        {
            Assert.Equal(expected, ReceiptHeader.Preselect(mode, hasLogo));
        }

        [Fact]
        public void The_Mode_Survives_The_Profile_Cache_And_Defaults_When_Missing()
        {
            Assert.Null(ReceiptProfile.Parse("{\"ok\":true,\"store_name\":\"x\"}").LogoMode);   // not chosen = auto
            Assert.Equal("none", ReceiptProfile.Parse("{\"ok\":true,\"logo_mode\":\"none\"}").LogoMode);
            Assert.Null(ReceiptProfile.Parse("{\"ok\":true,\"logo_mode\":\"weird\"}").LogoMode);
            var p = new ReceiptProfile { LogoMode = "own" };
            Assert.Equal("own", ReceiptProfile.Parse(p.ToJson()).LogoMode);
        }

        [Fact]
        public void The_First_Line_Splits_Off_For_The_Enlarged_Name()
        {
            string first, rest;
            ReceiptHeader.SplitFirstLine("   متجر النور   \r\nعنوان\r\nت: 010\r\n", out first, out rest);
            Assert.Equal("متجر النور", first);
            Assert.StartsWith("عنوان", rest);
            ReceiptHeader.SplitFirstLine("only", out first, out rest);
            Assert.Equal("only", first);
            Assert.Equal("", rest);
        }

        [Fact]
        public async System.Threading.Tasks.Task The_Setter_Sends_A_Normalized_Mode()
        {
            var stub = new StubHandler().Ok("{\"ok\":true}").Ok("{\"ok\":true}");
            var rpc = new Delwaqty.Pos.Core.Sync.SyncClient("https://proj.supabase.co", "anon", new System.Net.Http.HttpClient(stub));
            await rpc.SetReceiptLogoMode("m-1", "NONE");
            Assert.Contains("cashier_receipt_logo_mode_set", stub.Requests[0].Url);
            Assert.Contains("\"p_mode\":\"none\"", stub.Requests[0].Body);
            await rpc.SetReceiptLogoMode("m-1", "junk");
            Assert.Contains("\"p_mode\":\"delwaqty\"", stub.Requests[1].Body);
        }
    }
}
