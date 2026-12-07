using System;
using System.IO;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sales;
using Microsoft.Data.Sqlite;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// Selling by weight: a butcher's 0.75 kg of beef, and the two 0.4 kg lines that
    /// are the case a whole-number stock figure breaks on.
    /// </summary>
    public sealed class WeightSellingTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "weightsell-" + Guid.NewGuid().ToString("N"));

        public void Dispose()
        {
            try { if (Directory.Exists(_dir)) Directory.Delete(_dir, true); } catch { }
        }

        [Fact]
        public void A_weighted_line_is_stored_at_a_precision_a_return_can_reverse()
        {
            // Three decimals is what the stock movement and the server keep. Selling 0.3333
            // and returning 0.3333 leaves a 0.0003 remainder that nothing can ever reverse,
            // so the line is rounded once, before anything is priced from it.
            var sale = new SaleBuilder();
            sale.AddLine(new SaleLine { Name = "لحم", Qty = 0.3333m, UnitPrice = 340.55m, Unit = "kg", IsWeightBased = true });

            var line = sale.Lines[0];
            Assert.Equal(0.333m, line.Qty);
            Assert.Equal(113.40m, line.Total);   // priced from 0.333, not from 0.3333

            // A weight that rounds away is refused rather than sold as zero - and the rule
            // the entry points call is the one that decides, so the refusal can happen at the
            // field instead of mid-build.
            decimal rounded;
            Assert.False(SaleBuilder.TryRoundWeight(0.0001m, out rounded));
            Assert.True(SaleBuilder.TryRoundWeight(0.3333m, out rounded));
            Assert.Equal(0.333m, rounded);

            // AddLine's throw stays as the backstop for a caller that skipped the rule.
            Assert.Throws<ArgumentOutOfRangeException>(() => new SaleBuilder().AddLine(
                new SaleLine { Name = "لحم", Qty = 0.0001m, UnitPrice = 340.55m, Unit = "kg", IsWeightBased = true }));
        }

        [Fact]
        public void A_weighted_line_is_exact_to_the_piastre()
        {
            var line = new SaleLine { Name = "لحم بقري", Qty = 0.75m, UnitPrice = 340m, Unit = "kg" };
            Assert.Equal(255.00m, line.Total);
        }

        [Fact]
        public void Two_partial_kilo_lines_are_each_exact_and_sum_to_the_kilo_price()
        {
            // The server case this exists for: two 0.4 kg lines must not become two whole
            // units. At the till the money is per line, so 0.4 and 0.4 is 136 + 136.
            var a = new SaleLine { Name = "لحم", Qty = 0.4m, UnitPrice = 340m, Unit = "kg" };
            var b = new SaleLine { Name = "لحم", Qty = 0.4m, UnitPrice = 340m, Unit = "kg" };
            Assert.Equal(136.00m, a.Total);
            Assert.Equal(136.00m, b.Total);
            Assert.Equal(272.00m, a.Total + b.Total);
        }

        [Fact]
        public void A_third_decimal_does_not_drift()
        {
            // 0.333 kg at 340 is 113.22 after one rounding, not 113.219999.
            var line = new SaleLine { Name = "لحم", Qty = 0.333m, UnitPrice = 340m, Unit = "kg" };
            Assert.Equal(113.22m, line.Total);
        }

        [Fact]
        public void A_discount_comes_off_the_weighted_line_once()
        {
            var line = new SaleLine { Name = "لحم", Qty = 0.75m, UnitPrice = 340m, Unit = "kg", DiscountAmount = 5m };
            Assert.Equal(250.00m, line.Total);
        }

        [Theory]
        [InlineData("kg", true)]
        [InlineData("KG", true)]
        [InlineData(" g ", true)]
        [InlineData("piece", false)]
        [InlineData("pack", false)]
        [InlineData("", false)]
        [InlineData(null, false)]
        public void Only_weights_are_sold_by_weight(string unit, bool expected)
        {
            Assert.Equal(expected, SaleLine.IsWeightUnit(unit));
        }

        [Theory]
        [InlineData("kg", "كجم")]
        [InlineData("g", "جم")]
        [InlineData("litre", "لتر")]
        [InlineData("pack", "عبوة")]
        [InlineData("piece", "")]
        [InlineData(null, "")]
        public void The_receipt_has_a_word_for_the_unit(string unit, string label)
        {
            Assert.Equal(label, new SaleLine { Unit = unit }.UnitLabel);
        }

        [Fact]
        public void The_cache_keeps_the_unit_and_returns_it()
        {
            Directory.CreateDirectory(_dir);
            using (var cache = new RetailCatalogCache(Path.Combine(_dir, "products.db")))
            {
                cache.Upsert(new RetailProduct { Id = "p1", NameAr = "لحم بقري", Price = 340m, Unit = "KG" });
                cache.Upsert(new RetailProduct { Id = "p2", NameAr = "أرز", Price = 28m });
            }
            using (var cache = new RetailCatalogCache(Path.Combine(_dir, "products.db")))
            {
                Assert.Equal("kg", cache.ById("p1").Unit);   // stored lower-cased
                Assert.Null(cache.ById("p2").Unit);          // a piece has no unit
            }
        }

        [Fact]
        public void Every_reader_over_the_catalogue_returns_the_unit()
        {
            // Four queries feed the same reader, and one of them was left without the unit
            // column: CI found it as an ordinal-8 read on an eight-column result. A product
            // list that quietly loses the unit turns kilos into pieces, so each reader is
            // exercised here rather than trusting that they were all edited together.
            Directory.CreateDirectory(_dir);
            using (var cache = new RetailCatalogCache(Path.Combine(_dir, "products.db")))
            {
                cache.Upsert(new RetailProduct { Id = "p1", Name = "beef", NameAr = "لحم بقري", Price = 340m, Unit = "kg" });

                Assert.Equal("kg", cache.ById("p1").Unit);          // ById
                Assert.Equal("kg", cache.All()[0].Unit);            // All
                var hits = cache.Search("لحم", 10);                  // Search
                Assert.Single(hits);
                Assert.Equal("kg", hits[0].Product.Unit);
            }
        }

        [Fact]
        public void A_catalogue_created_before_units_existed_gains_the_column_and_keeps_its_rows()
        {
            // The upgrade path that matters: a shop's existing products.db has no unit
            // column. Opening it must add the column, not recreate the table - losing a
            // shop's catalogue on an update is worse than any feature.
            Directory.CreateDirectory(_dir);
            var path = Path.Combine(_dir, "products.db");
            using (var db = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = path, Pooling = false }.ToString()))
            {
                db.Open();
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText =
                        "CREATE TABLE products (id TEXT PRIMARY KEY, name TEXT, name_ar TEXT," +
                        " price REAL NOT NULL DEFAULT 0, stock REAL, barcode TEXT, search_norm TEXT, updated_at TEXT);" +
                        "INSERT INTO products (id, name_ar, price) VALUES ('old-1', 'أرز', 28);";
                    cmd.ExecuteNonQuery();
                }
            }
            using (var cache = new RetailCatalogCache(path))
            {
                var row = cache.ById("old-1");
                Assert.NotNull(row);
                Assert.Equal(28m, row.Price);
                Assert.Null(row.Unit);
                cache.Upsert(new RetailProduct { Id = "old-1", NameAr = "أرز", Price = 30m, Unit = "kg" });
                Assert.Equal("kg", cache.ById("old-1").Unit);
                Assert.Equal(30m, cache.ById("old-1").Price);
            }
        }
    }
}
