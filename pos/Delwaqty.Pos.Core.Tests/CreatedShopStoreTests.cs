using System;
using System.IO;
using Delwaqty.Pos.Core.Accounts;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class CreatedShopStoreTests : IDisposable
    {
        private const string Shop = "11111111-2222-3333-4444-555555555555";
        private const string Owner = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee";
        private const string SomeoneElse = "99999999-8888-7777-6666-555555555555";

        private readonly string _dir = Path.Combine(Path.GetTempPath(), "created-shop-" + Guid.NewGuid().ToString("N"));

        public CreatedShopStoreTests() { Directory.CreateDirectory(_dir); }

        public void Dispose()
        {
            try { Directory.Delete(_dir, true); } catch { }
        }

        [Fact]
        public void Round_Trips_For_The_Same_Account()
        {
            CreatedShopStore.Save(_dir, Owner, Shop);
            Assert.Equal(Shop, CreatedShopStore.Load(_dir, Owner));
        }

        [Fact]
        public void Another_Account_On_The_Same_Pc_Never_Inherits_It()
        {
            // Two accounts can sign in on one till. The hint belongs to the account
            // that created the shop, not to the machine.
            CreatedShopStore.Save(_dir, Owner, Shop);
            Assert.Null(CreatedShopStore.Load(_dir, SomeoneElse));
        }

        [Fact]
        public void Forget_Drops_It()
        {
            CreatedShopStore.Save(_dir, Owner, Shop);
            CreatedShopStore.Forget(_dir);
            Assert.Null(CreatedShopStore.Load(_dir, Owner));
            Assert.False(File.Exists(CreatedShopStore.PathFor(_dir)));
        }

        [Fact]
        public void A_Corrupt_File_Is_No_Hint_At_All()
        {
            File.WriteAllText(CreatedShopStore.PathFor(_dir), "{ this is not json");
            Assert.Null(CreatedShopStore.Load(_dir, Owner));
        }

        [Fact]
        public void A_Shop_Id_That_Is_Not_A_Uuid_Is_Refused()
        {
            File.WriteAllText(CreatedShopStore.PathFor(_dir),
                "{\"user_id\":\"" + Owner + "\",\"shop_id\":\"shop-1\"}");
            Assert.Null(CreatedShopStore.Load(_dir, Owner));
        }

        [Fact]
        public void Nothing_Is_Written_Without_An_Account_Or_A_Shop()
        {
            CreatedShopStore.Save(_dir, null, Shop);
            CreatedShopStore.Save(_dir, Owner, null);
            CreatedShopStore.Save(null, Owner, Shop);
            Assert.False(File.Exists(CreatedShopStore.PathFor(_dir)));
        }

        [Fact]
        public void A_File_From_A_Build_That_Stored_No_User_Is_Refused()
        {
            File.WriteAllText(CreatedShopStore.PathFor(_dir), "{\"shop_id\":\"" + Shop + "\"}");
            Assert.Null(CreatedShopStore.Load(_dir, Owner));
        }
    }
}
