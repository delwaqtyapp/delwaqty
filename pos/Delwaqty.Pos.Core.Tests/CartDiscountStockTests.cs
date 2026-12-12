using System;
using System.ComponentModel;
using System.IO;
using System.Linq;
using Delwaqty.Pos.Core.Catalog;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// Internal test 2026-12-11, defects 2, 4 and 6 (cashier fix lane 3):
    /// cart columns bound to fields, a discount that outlived its bill,
    /// and a local stock balance that never moved on a sale. Every test
    /// here fails on the pre-fix code.
    /// </summary>
    public class CartDiscountStockTests : IDisposable
    {
        private readonly string _dir =
            Path.Combine(Path.GetTempPath(), "cartfix-" + Guid.NewGuid());
        public CartDiscountStockTests() { Directory.CreateDirectory(_dir); }
        public void Dispose()
        {
            Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
            Directory.Delete(_dir, true);
        }

        private static SaleLine Line(string id, string name, decimal qty, decimal price)
        {
            return new SaleLine { ProductId = id, Name = name, Qty = qty, UnitPrice = price };
        }

        // ---- defect 2: the cart grid binds to properties, not fields ----

        [Fact]
        public void Cart_Columns_Bind_To_Properties_Not_Fields()
        {
            // MainWindow.xaml binds Name/Qty/UnitPrice/Total. WPF bindings
            // only see properties: as fields these rendered blank rows.
            foreach (var name in new[] { "Name", "Qty", "UnitPrice", "Total" })
            {
                Assert.NotNull(typeof(SaleLine).GetProperty(name));
                Assert.Null(typeof(SaleLine).GetField(name));
            }
        }

        [Fact]
        public void Editing_Qty_Or_Price_Notifies_And_Retotals()
        {
            var line = Line("item-1", "زيت", 1, 50);
            var seen = new System.Collections.Generic.List<string>();
            ((INotifyPropertyChanged)line).PropertyChanged +=
                (s, e) => seen.Add(e.PropertyName);

            line.Qty = 3;                 // the direct grid edit
            Assert.Equal(150, line.Total);
            line.UnitPrice = 40;
            Assert.Equal(120, line.Total);
            Assert.Contains("Qty", seen);
            Assert.Contains("UnitPrice", seen);
            Assert.Contains("Total", seen);
        }

        [Fact]
        public void Invalid_Direct_Edits_Keep_The_Old_Value()
        {
            var line = Line("item-1", "زيت", 2, 50);
            line.Qty = 0;
            line.Qty = -1;
            line.UnitPrice = -5;
            line.Name = "  ";
            Assert.Equal(2, line.Qty);
            Assert.Equal(50, line.UnitPrice);
            Assert.Equal("زيت", line.Name);
            Assert.Equal(100, line.Total);
        }

        // ---- defect 4: the discount is re-clamped on every cart change ----

        [Fact]
        public void Removing_A_Line_Reclamps_The_Discount()
        {
            var s = new SaleBuilder();
            s.AddLine(Line("a", "زيت", 1, 100));
            s.AddLine(Line("b", "سكر", 1, 50));
            s.SetDiscount(120);
            s.RemoveLineAt(0);            // subtotal 50, discount was 120
            Assert.Equal(50, s.DiscountAmount);
            Assert.Equal(0, s.Total);
            // Adding a line afterwards must not revive the old discount.
            s.AddLine(Line("c", "شاي", 1, 200));
            Assert.Equal(50, s.DiscountAmount);
            Assert.Equal(200, s.Total);
        }

        [Fact]
        public void Shrinking_Qty_Reclamps_The_Discount()
        {
            var s = new SaleBuilder();
            var line = Line("a", "زيت", 2, 50);
            s.AddLine(line);
            s.SetDiscount(90);
            line.Qty -= 1;                // BumpQty(-1) / grid edit path
            Assert.Equal(50, s.Subtotal);
            Assert.Equal(50, s.DiscountAmount);
            Assert.Equal(0, s.Total);
        }

        [Fact]
        public void Cutting_The_Price_Reclamps_The_Discount()
        {
            var s = new SaleBuilder();
            var line = Line("a", "زيت", 1, 100);
            s.AddLine(line);
            s.SetDiscount(80);
            line.UnitPrice = 60;          // direct price edit in the grid
            Assert.Equal(60, s.DiscountAmount);
            Assert.Equal(0, s.Total);
        }

        [Fact]
        public void Close_Clamps_Before_The_Receipt_Is_Built()
        {
            var s = new SaleBuilder();
            s.AddLine(Line("a", "زيت", 1, 100));
            s.AddLine(Line("b", "سكر", 1, 50));
            s.SetDiscount(120);
            s.RemoveLineAt(0);
            s.Close();
            Assert.True(s.DiscountAmount <= s.Subtotal);
            var receipt = ReceiptBuilder.Build(
                new ReceiptBuilder.Context { StoreName = "محل", SaleId = "x" }, s);
            Assert.DoesNotContain("120", receipt);
        }

        // ---- defect 6: local stock decrements with the sale ----

        private string CatalogPath { get { return Path.Combine(_dir, "products.db"); } }
        private string PosPath { get { return Path.Combine(_dir, "pos.db"); } }

        private void SeedCatalog()
        {
            using (var cache = new RetailCatalogCache(CatalogPath))
            {
                cache.Upsert(new RetailProduct
                    { Id = "item-1", NameAr = "زيت", Price = 10, Stock = 5 });
                cache.Upsert(new RetailProduct
                    { Id = "item-2", NameAr = "سكر", Price = 10, Stock = null });
            }
        }

        private decimal? StockOf(string id)
        {
            using (var cache = new RetailCatalogCache(CatalogPath))
                return cache.ById(id).Stock;
        }

        private static SaleBuilder Sale(params SaleLine[] lines)
        {
            var s = new SaleBuilder();
            foreach (var l in lines) s.AddLine(l);
            s.AddPayment("cash", s.Total);
            s.Close();
            return s;
        }

        [Fact]
        public void A_Sale_Decrements_The_Local_Balance()
        {
            SeedCatalog();
            using (var db = new PosLocalDb(PosPath))
            {
                var sale = Sale(Line("item-1", "زيت", 2, 10));
                var oversold = db.CommitSale(
                    OutboxPayloads.Sale(sale), sale, "shift-1", CatalogPath);
                Assert.Empty(oversold);
            }
            Assert.Equal(3, StockOf("item-1"));
        }

        [Fact]
        public void Duplicate_Lines_Of_One_Product_Decrement_Once_In_Total()
        {
            SeedCatalog();
            using (var db = new PosLocalDb(PosPath))
            {
                var sale = Sale(Line("item-1", "زيت", 1, 10),
                                Line("item-1", "زيت", 2, 10));
                db.CommitSale(OutboxPayloads.Sale(sale), sale, "shift-1", CatalogPath);
            }
            Assert.Equal(2, StockOf("item-1"));
        }

        [Fact]
        public void Selling_Past_The_Balance_Warns_And_Still_Records()
        {
            SeedCatalog();
            using (var db = new PosLocalDb(PosPath))
            {
                var sale = Sale(Line("item-1", "زيت", 8, 10));
                var oversold = db.CommitSale(
                    OutboxPayloads.Sale(sale), sale, "shift-1", CatalogPath);
                // Warned by name, not blocked: op + journal recorded, the
                // local balance tells the truth (negative) until a pull.
                var warning = Assert.Single(oversold);
                Assert.Equal("زيت", warning.Name);
                Assert.Equal(8, warning.Requested);
                Assert.Equal(5, warning.AvailableBefore);
                Assert.Equal(1, db.Outbox.PendingCount());
                Assert.Single(db.Sales.Recent(5));
            }
            Assert.Equal(-3, StockOf("item-1"));
        }

        [Fact]
        public void Untracked_And_Quick_Lines_Do_Not_Move_A_Balance()
        {
            SeedCatalog();
            using (var db = new PosLocalDb(PosPath))
            {
                var sale = Sale(Line("item-2", "سكر", 3, 10),
                                Line(null, "صنف سريع", 1, 10),
                                Line("gone", "محذوف", 1, 10));
                var oversold = db.CommitSale(
                    OutboxPayloads.Sale(sale), sale, "shift-1", CatalogPath);
                Assert.Empty(oversold);
            }
            Assert.Null(StockOf("item-2"));
            Assert.Equal(5, StockOf("item-1"));
        }

        [Fact]
        public void A_Retried_Commit_Does_Not_Decrement_Twice()
        {
            SeedCatalog();
            using (var db = new PosLocalDb(PosPath))
            {
                var sale = Sale(Line("item-1", "زيت", 2, 10));
                var op = OutboxPayloads.Sale(sale);
                db.CommitSale(op, sale, "shift-1", CatalogPath);
                // The op/journal inserts are INSERT OR IGNORE, so a retry
                // records nothing new — the stock must not move again.
                var again = db.CommitSale(op, sale, "shift-1", CatalogPath);
                Assert.Empty(again);
                Assert.Equal(1, db.Outbox.PendingCount());
                Assert.Single(db.Sales.Recent(5));
            }
            Assert.Equal(3, StockOf("item-1"));
        }

        [Fact]
        public void A_Failed_Decrement_Rolls_The_Whole_Sale_Back()
        {
            SeedCatalog();
            // Failure injection inside the commit transaction: any stock
            // UPDATE aborts. The sale must roll back with the decrement —
            // no op, no journal row, balance untouched (one transaction
            // across both files, not two writes that can split).
            using (var raw = new Microsoft.Data.Sqlite.SqliteConnection(
                "Data Source=" + CatalogPath + ";Pooling=false"))
            {
                raw.Open();
                using (var cmd = raw.CreateCommand())
                {
                    cmd.CommandText =
                        "CREATE TRIGGER fail_stock_update BEFORE UPDATE ON products " +
                        "BEGIN SELECT RAISE(ABORT, 'injected'); END;";
                    cmd.ExecuteNonQuery();
                }
            }
            using (var db = new PosLocalDb(PosPath))
            {
                var sale = Sale(Line("item-1", "زيت", 2, 10));
                Assert.ThrowsAny<Exception>(() => db.CommitSale(
                    OutboxPayloads.Sale(sale), sale, "shift-1", CatalogPath));
                Assert.Equal(0, db.Outbox.PendingCount());
                Assert.Empty(db.Sales.Recent(5));
            }
            Assert.Equal(5, StockOf("item-1"));
        }

        [Fact]
        public void Fractional_Quantities_Decrement_Fractionally()
        {
            using (var cache = new RetailCatalogCache(CatalogPath))
                cache.Upsert(new RetailProduct
                    { Id = "item-1", NameAr = "جبن", Price = 100, Stock = 2.5m });
            using (var db = new PosLocalDb(PosPath))
            {
                var sale = Sale(Line("item-1", "جبن", 0.5m, 100));
                var oversold = db.CommitSale(
                    OutboxPayloads.Sale(sale), sale, "shift-1", CatalogPath);
                Assert.Empty(oversold);
            }
            Assert.Equal(2, StockOf("item-1"));
        }
    }
}
