using Delwaqty.Pos.Core.Auth;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class ShopAnswerTests
    {
        private const string Shop = "11111111-2222-3333-4444-555555555555";

        [Fact]
        public void A_Quoted_Uuid_Is_A_Shop()
        {
            // PostgREST answers a uuid return as a JSON string.
            var a = ShopAnswer.Parse("\"" + Shop + "\"");
            Assert.Equal(ShopAnswerKind.Shop, a.Kind);
            Assert.Equal(Shop, a.ShopId);
        }

        [Fact]
        public void A_Bare_Uuid_Is_A_Shop_Too()
        {
            var a = ShopAnswer.Parse(Shop);
            Assert.Equal(ShopAnswerKind.Shop, a.Kind);
            Assert.Equal(Shop, a.ShopId);
        }

        [Fact]
        public void The_Documented_Null_Answer_Is_NoShop()
        {
            Assert.Equal(ShopAnswerKind.NoShop, ShopAnswer.Parse("null").Kind);
            Assert.Equal(ShopAnswerKind.NoShop, ShopAnswer.Parse(" null ").Kind);
            Assert.Equal(ShopAnswerKind.NoShop, ShopAnswer.Parse("").Kind);
            Assert.Equal(ShopAnswerKind.NoShop, ShopAnswer.Parse(null).Kind);
        }

        [Fact]
        public void Anything_Else_Is_Unreadable_And_Never_NoShop()
        {
            // Reading this as NoShop opened the create-my-shop screen for an account
            // that may well have a shop, and "بعدين" then ran the till unlinked.
            var a = ShopAnswer.Parse("\"not-a-uuid\"");
            Assert.Equal(ShopAnswerKind.Unreadable, a.Kind);
            Assert.Null(a.ShopId);
            Assert.Equal("not-a-uuid", a.Raw);
        }

        [Fact]
        public void An_Unreadable_Answer_Is_Cut_For_The_Error_Line()
        {
            var longGarbage = new string('x', ShopAnswer.RawLimit * 3);
            var a = ShopAnswer.Parse(longGarbage);
            Assert.Equal(ShopAnswerKind.Unreadable, a.Kind);
            Assert.Equal(ShopAnswer.RawLimit, a.Raw.Length);
        }

        [Fact]
        public void An_Error_Document_Is_Unreadable()
        {
            var a = ShopAnswer.Parse("{\"message\":\"JWT expired\"}");
            Assert.Equal(ShopAnswerKind.Unreadable, a.Kind);
        }
    }
}
