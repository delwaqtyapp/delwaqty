using System.Collections.Generic;
using System.IO;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sales;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// A cart line is a snapshot. If an import or a sync pull marks the
    /// product unavailable after the line was rung, paying must refuse and
    /// name the line — Available carries no reason, so it may be a licence
    /// withdrawal, not just a search hide.
    /// </summary>
    public class CartAvailabilityCheckTests
    {
        private static SaleLine Line(string productId, string name)
        {
            return new SaleLine
            {
                ProductId = productId, Name = name, Qty = 1, UnitPrice = 10m,
            };
        }

        private static System.Func<string, RetailProduct> Catalog(
            params RetailProduct[] products)
        {
            var byId = new Dictionary<string, RetailProduct>();
            foreach (var p in products) byId[p.Id] = p;
            return id =>
            {
                RetailProduct p;
                return byId.TryGetValue(id, out p) ? p : null;
            };
        }

        [Fact]
        public void Available_Product_Passes()
        {
            var lines = new[] { Line("p1", "أرز") };
            var blocked = CartAvailabilityCheck.BlockedLines(lines,
                Catalog(new RetailProduct { Id = "p1", Available = true, Unit = "piece" }));
            Assert.Empty(blocked);
        }

        [Fact]
        public void Unavailable_Product_Is_Refused_And_Named()
        {
            var lines = new[] { Line("p1", "أرز") };
            var blocked = CartAvailabilityCheck.BlockedLines(lines,
                Catalog(new RetailProduct { Id = "p1", Available = false, Unit = "piece" }));
            Assert.Single(blocked);
            Assert.Contains("أرز", CartAvailabilityCheck.RefusalMessage(blocked));
        }

        [Fact]
        public void Unrecognised_Unit_Is_Refused_By_The_Same_Rule()
        {
            var lines = new[] { Line("p1", "زيت") };
            var blocked = CartAvailabilityCheck.BlockedLines(lines,
                Catalog(new RetailProduct { Id = "p1", Available = true, Unit = "crate" }));
            Assert.Single(blocked);
            Assert.Contains("زيت", CartAvailabilityCheck.RefusalMessage(blocked));
        }

        [Fact]
        public void Quick_Line_Without_Product_Passes()
        {
            var lines = new[] { Line(null, "صنف سريع"), Line("", "صنف سريع آخر") };
            var blocked = CartAvailabilityCheck.BlockedLines(lines, Catalog());
            Assert.Empty(blocked);
        }

        [Fact]
        public void Every_Blocked_Line_Is_Named_And_Available_Ones_Are_Not()
        {
            var lines = new[]
            {
                Line("p1", "أرز"), Line("p2", "سكر"), Line("p3", "زيت"),
            };
            var blocked = CartAvailabilityCheck.BlockedLines(lines, Catalog(
                new RetailProduct { Id = "p1", Available = false },
                new RetailProduct { Id = "p2", Available = true },
                new RetailProduct { Id = "p3", Available = false }));
            Assert.Equal(2, blocked.Count);
            var message = CartAvailabilityCheck.RefusalMessage(blocked);
            Assert.Contains("أرز", message);
            Assert.Contains("زيت", message);
            Assert.DoesNotContain("سكر", message);
        }

        [Fact]
        public void Missing_Catalogue_Row_Is_Refused_And_Named()
        {
            // A full pull omits unavailable products and the cached row is
            // deleted; a hard delete arrives as a tombstone. "Row gone" is
            // how a withdrawal reaches an open cart, so it refuses too.
            var lines = new[] { Line("gone", "أرز") };
            var blocked = CartAvailabilityCheck.BlockedLines(lines, Catalog());
            Assert.Single(blocked);
            Assert.Contains("أرز", CartAvailabilityCheck.RefusalMessage(blocked));
        }

        [Fact]
        public void Product_Rung_Then_Marked_Unavailable_Refuses_Pay_Until_Line_Removed()
        {
            var path = Path.Combine(Path.GetTempPath(),
                "cart-availability-" + System.Guid.NewGuid() + ".db");
            var cache = new RetailCatalogCache(path);
            try
            {
                cache.Upsert(new RetailProduct
                {
                    Id = "p1", Name = "Rice", NameAr = "أرز",
                    Price = 120, Available = true, Unit = "piece",
                });
                var sale = new SaleBuilder();
                sale.AddLine(Line("p1", "أرز"));
                Assert.Empty(CartAvailabilityCheck.BlockedLines(sale.Lines, cache.ById));

                // The import/pull lands while the cart is open.
                var row = cache.ById("p1");
                row.Available = false;
                cache.Upsert(row);

                var blocked = CartAvailabilityCheck.BlockedLines(sale.Lines, cache.ById);
                Assert.Single(blocked);
                // Refusal leaves the cart exactly as it was: nothing sold,
                // nothing silently dropped.
                Assert.Single(sale.Lines);
                Assert.Equal("أرز", sale.Lines[0].Name);

                // Same refusal when the row is deleted outright (full pull
                // omitting an unavailable product, or a tombstone).
                cache.Delete("p1");
                Assert.Single(CartAvailabilityCheck.BlockedLines(sale.Lines, cache.ById));
                Assert.Single(sale.Lines);

                sale.RemoveLineAt(0);
                sale.AddLine(Line(null, "صنف سريع"));
                Assert.Empty(CartAvailabilityCheck.BlockedLines(sale.Lines, cache.ById));
            }
            finally
            {
                cache.Dispose();
                Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
                File.Delete(path);
            }
        }
    }
}
