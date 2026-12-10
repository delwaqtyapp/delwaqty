using System;
using System.Globalization;
using System.IO;
using System.Threading;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The figures the server sends and the till reads back. These are money: a price read with
    /// the device's culture on a comma-decimal Windows is a ten-for-one rise, and a price the
    /// applier cannot read used to be written as 0.00 - a product the shop gives away, looking
    /// exactly like the platform setting the price.
    /// </summary>
    public class PullApplierFiguresTests : IDisposable
    {
        private readonly string _path;
        private readonly RetailCatalogCache _cache;

        public PullApplierFiguresTests()
        {
            _path = Path.Combine(Path.GetTempPath(), "pull-figures-" + Guid.NewGuid().ToString("N") + ".db");
            _cache = new RetailCatalogCache(_path);
        }

        public void Dispose()
        {
            _cache.Dispose();
            try { File.Delete(_path); } catch { }
        }

        private static string Product(string id, string price, string stock = "null")
        {
            return "{\"id\":\"" + id + "\",\"name\":\"Tomato\",\"name_ar\":\"طماطم\",\"price\":" + price
                + ",\"stock\":" + stock + ",\"barcode\":\"6220001\"}";
        }

        private static string Pull(params string[] products)
        {
            return "{\"ok\":true,\"products\":[" + string.Join(",", products) + "]}";
        }

        /// <summary>Run the body on a device whose decimal separator is a comma.</summary>
        private static void OnCommaDecimalDevice(Action body)
        {
            var previous = Thread.CurrentThread.CurrentCulture;
            Thread.CurrentThread.CurrentCulture = new CultureInfo("de-DE");
            try { body(); }
            finally { Thread.CurrentThread.CurrentCulture = previous; }
        }

        [Fact]
        public void A_Server_Price_With_A_Dot_Is_12_50_On_A_Comma_Decimal_Device()
        {
            // de-DE reads "." as a group separator, so the old reader made this 1250.00: a ten
            // for one rise the merchant never typed, on every product in the pull.
            OnCommaDecimalDevice(() =>
            {
                PullApplier.Apply(Pull(Product("p-1", "\"12.50\"")), _cache);

                var product = _cache.ById("p-1");
                Assert.NotNull(product);
                Assert.Equal(12.50m, product.Price);
            });
        }

        [Fact]
        public void A_Price_The_Till_Cannot_Read_Stops_The_Pull_And_Names_The_Product()
        {
            var ex = Assert.Throws<PullApplier.PullFigureUnreadable>(
                () => PullApplier.Apply(Pull(Product("p-bad", "\"abc\"")), _cache));

            Assert.Contains("p-bad", ex.Message);
            Assert.Contains("السعر", ex.Message);
            Assert.Contains("abc", ex.Message);
            Assert.Equal("price", ex.Field);
            // Nothing written: not a zero, not a stale row, nothing.
            Assert.Null(_cache.ById("p-bad"));
        }

        [Fact]
        public void A_Refusal_Anywhere_In_The_Window_Leaves_The_Catalogue_Exactly_As_It_Was()
        {
            // The good row comes first, so a per-row write would leave the shop with one product
            // at the new price and the rest at the old - a half-applied catalogue with no screen
            // that says which rows moved. A refusal must leave the till as it was.
            var ex = Assert.Throws<PullApplier.PullFigureUnreadable>(() => PullApplier.Apply(
                Pull(Product("p-good", "12.50"), Product("p-bad", "\"abc\"")), _cache));

            Assert.Contains("p-bad", ex.Where);
            Assert.Null(_cache.ById("p-good"));
            Assert.Null(_cache.ById("p-bad"));
        }

        [Fact]
        public void A_Price_With_A_Group_Separator_Is_Refused_Rather_Than_Read_As_A_Smaller_Number()
        {
            // "1,250.00" read loosely is 1.2500 - a 1000x drop. Refused instead.
            var ex = Assert.Throws<PullApplier.PullFigureUnreadable>(
                () => PullApplier.Apply(Pull(Product("p-1", "\"1,250.00\"")), _cache));
            Assert.Equal("price", ex.Field);
        }

        [Fact]
        public void A_Product_With_No_Price_At_All_Stops_The_Pull()
        {
            // products.price is numeric NOT NULL on the server, so a row without one is a
            // malformed response. The old code wrote 0.00 and moved on.
            var ex = Assert.Throws<PullApplier.PullFigureUnreadable>(
                () => PullApplier.Apply("{\"ok\":true,\"products\":[{\"id\":\"p-noprice\",\"name\":\"Tea\"}]}", _cache));
            Assert.Equal("price", ex.Field);
            Assert.Contains("p-noprice", ex.Message);
            Assert.Null(_cache.ById("p-noprice"));
        }

        [Fact]
        public void A_Stock_The_Till_Cannot_Read_Stops_The_Pull_Rather_Than_Becoming_Untracked()
        {
            // Null stock means "no figure", which this till shows as "-" and sells freely. An
            // unreadable figure silently becoming that would switch a tracked product to untracked.
            var ex = Assert.Throws<PullApplier.PullFigureUnreadable>(
                () => PullApplier.Apply(Pull(Product("p-1", "12.50", "\"many\"")), _cache));
            Assert.Equal("stock", ex.Field);
            Assert.Contains("المخزون", ex.Message);
        }

        [Fact]
        public void A_Null_Stock_Is_Still_Untracked_And_Not_A_Refusal()
        {
            PullApplier.Apply(Pull(Product("p-1", "12.50", "null")), _cache);

            var product = _cache.ById("p-1");
            Assert.NotNull(product);
            Assert.Null(product.Stock);
        }

        [Fact]
        public void A_Customer_Balance_That_Cannot_Be_Read_Stops_The_Pull()
        {
            var pull = "{\"ok\":true,\"customers\":[{\"id\":\"c-1\",\"name\":\"Ahmed\",\"phone\":\"0100\","
                + "\"balance\":\"owe you\"}]}";
            var ex = Assert.Throws<PullApplier.PullFigureUnreadable>(() => PullApplier.Apply(pull, _cache));
            Assert.Equal("balance", ex.Field);
            Assert.Contains("c-1", ex.Message);
        }
    }
}
