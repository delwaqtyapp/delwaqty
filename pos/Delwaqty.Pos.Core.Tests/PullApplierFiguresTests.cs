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
    /// exactly like the platform setting the price. A refusal has to leave the catalogue as it
    /// was, because half a catalogue at the new prices is the state a merchant can least reason
    /// about.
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
        public void A_Json_Number_Price_Is_Read_The_Same_On_A_Comma_Decimal_Device()
        {
            // The server builds the payload with jsonb_build_object over a numeric column, so the
            // price normally arrives as a JSON number. A JSON number carries its own value and no
            // culture reaches it; this test is the control for the one above.
            OnCommaDecimalDevice(() =>
            {
                PullApplier.Apply(Pull(Product("p-1", "12.5")), _cache);
                Assert.Equal(12.5m, _cache.ById("p-1").Price);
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
            Assert.Contains("p-bad", ex.Who);
            // Nothing written: not a zero, not a stale row, nothing.
            Assert.Null(_cache.ById("p-bad"));
        }

        [Fact]
        public void A_Refusal_Anywhere_In_The_Window_Leaves_The_Catalogue_Exactly_As_It_Was()
        {
            // The good row comes first, and it would have MOVED an existing row: a per-row write
            // leaves the shop with that product at the new price and the rest at the old - a
            // half-applied catalogue with no screen that says which rows moved. A refusal must
            // leave the till as it was, down to the row it never reached.
            _cache.Upsert(new RetailProduct { Id = "p-good", Name = "Tomato", Price = 9.00m });
            _cache.Upsert(new RetailProduct { Id = "p-untouched", Name = "Salt", Price = 5.00m });

            var ex = Assert.Throws<PullApplier.PullFigureUnreadable>(() => PullApplier.Apply(
                Pull(Product("p-good", "12.50"), Product("p-bad", "\"abc\"")), _cache));

            Assert.Contains("p-bad", ex.Who);
            Assert.Equal(9.00m, _cache.ById("p-good").Price);
            Assert.Equal(5.00m, _cache.ById("p-untouched").Price);
            Assert.Null(_cache.ById("p-bad"));
        }

        [Fact]
        public void A_Tombstone_Is_Not_Applied_When_Another_Row_Refuses()
        {
            // The two lists are one window: a refusal in the product list must not leave the
            // deletions of the same response already carried out.
            _cache.Upsert(new RetailProduct { Id = "p-gone", Name = "Soap", Price = 7.00m });

            Assert.Throws<PullApplier.PullFigureUnreadable>(() => PullApplier.Apply(
                "{\"ok\":true,\"products\":[" + Product("p-bad", "\"abc\"") + "],"
                + "\"products_deleted\":[{\"id\":\"p-gone\"}]}", _cache));

            Assert.NotNull(_cache.ById("p-gone"));
        }

        [Fact]
        public void A_Full_Pull_Removal_Is_Not_Applied_When_A_Figure_Refuses()
        {
            // A full pull removes every cached product the server did not return. That sweep is
            // part of the same window: a refusal must not have removed the shelf first.
            _cache.Upsert(new RetailProduct { Id = "p-old", Name = "Soap", Price = 7.00m });

            Assert.Throws<PullApplier.PullFigureUnreadable>(() => PullApplier.Apply(
                Pull(Product("p-bad", "\"abc\"")), _cache, fullPull: true));

            Assert.NotNull(_cache.ById("p-old"));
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
        public void A_Number_Too_Large_For_A_Decimal_Stops_The_Pull_Rather_Than_Becoming_Zero()
        {
            var ex = Assert.Throws<PullApplier.PullFigureUnreadable>(
                () => PullApplier.Apply(Pull(Product("p-1", "1e400")), _cache));
            Assert.Equal("price", ex.Field);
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

        [Fact]
        public void A_Customer_With_No_Balance_At_All_Is_Still_Zero_And_Not_A_Refusal()
        {
            // 929 is the migration that added the debt ledger, so a pull from an older server
            // says nothing about a balance. Nothing is the true reading, not a guess at zero.
            var summary = PullApplier.Apply(
                "{\"ok\":true,\"customers\":[{\"id\":\"c-1\",\"name\":\"Ahmed\"}]}", _cache);

            Assert.Single(summary.CustomerList);
            Assert.Equal(0m, summary.CustomerList[0].Balance);
        }

        [Fact]
        public void An_Opening_Float_That_Cannot_Be_Read_Stops_The_Pull()
        {
            var pull = "{\"ok\":true,\"open_shift\":{\"id\":\"s-1\",\"opening_float\":\"cash\"}}";
            var ex = Assert.Throws<PullApplier.PullFigureUnreadable>(() => PullApplier.Apply(pull, _cache));
            Assert.Equal("opening_float", ex.Field);
            Assert.Contains("الوردية", ex.Who);
        }

        [Fact]
        public void A_Readable_Pull_Still_Applies_Every_List_It_Carries()
        {
            // The control: the two-phase apply must not have made a good pull do less.
            _cache.Upsert(new RetailProduct { Id = "p-old", Name = "Soap", Price = 7.00m });

            var summary = PullApplier.Apply(
                "{\"ok\":true,\"products\":[" + Product("p-1", "\"12.50\"", "3") + "],"
                + "\"products_deleted\":[{\"id\":\"p-old\"}],"
                + "\"customers\":[{\"id\":\"c-1\",\"name\":\"Ahmed\",\"balance\":\"41.25\"}],"
                + "\"open_shift\":{\"id\":\"s-1\",\"opening_float\":\"200.00\"}}", _cache);

            Assert.Equal(1, summary.Products);
            Assert.Equal(12.50m, _cache.ById("p-1").Price);
            Assert.Equal(3m, _cache.ById("p-1").Stock);
            Assert.Null(_cache.ById("p-old"));
            Assert.Equal(41.25m, summary.CustomerList[0].Balance);
            Assert.Equal(200.00m, summary.OpenShiftFloat);
        }
    }
}
