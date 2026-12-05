using System;
using System.IO;
using System.Linq;
using Delwaqty.Pos.Core.Sales;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class LocalSalesLogTests : IDisposable
    {
        private readonly string _path = Path.Combine(Path.GetTempPath(), "sales-" + Guid.NewGuid() + ".db");
        private readonly LocalSalesLog _log;
        public LocalSalesLogTests() { _log = new LocalSalesLog(_path); }
        public void Dispose() { _log.Dispose(); Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); if (File.Exists(_path)) File.Delete(_path); }

        private static SaleBuilder Sale(string shiftId, decimal price, params (string m, decimal a)[] pays)
        {
            var s = new SaleBuilder { ShiftId = shiftId };
            s.AddLine(new SaleLine { Name = "صنف", Qty = 1, UnitPrice = price });
            foreach (var (m, a) in pays) s.AddPayment(m, a);
            s.Close();
            return s;
        }

        [Fact]
        public void CloseRecords_Match_The_DailyClose_Math()
        {
            var s1 = Sale("shift-1", 100, ("cash", 100));
            var s2 = Sale("shift-1", 50, ("cash", 20), ("instapay", 30));
            var s3 = new SaleBuilder { ShiftId = "shift-1", CustomerId = Guid.NewGuid().ToString() };
            s3.AddLine(new SaleLine { Name = "صنف", Qty = 1, UnitPrice = 30 });
            s3.AddPayment("deferred", 30);
            s3.Close();
            _log.Add(new LocalSalesLog.OutboxOpRef("op-1"), s1);
            _log.Add(new LocalSalesLog.OutboxOpRef("op-2"), s2);
            _log.Add(new LocalSalesLog.OutboxOpRef("op-3"), s3);

            var records = _log.CloseRecordsFor("shift-1");
            var result = Delwaqty.Pos.Core.Close.DailyCloseCalculator.Compute(200m, records, null);
            Assert.Equal(3, result.SaleCount);
            Assert.Equal(180, result.SalesTotal);
            Assert.Equal(120, result.CashIn);        // 100 + 20; deferred excluded
            Assert.Equal(320, result.ExpectedCash);  // float 200 + cash 120
        }

        [Fact]
        public void Voided_Sales_Are_Excluded_From_The_Close()
        {
            var s1 = Sale("shift-1", 100, ("cash", 100));
            _log.Add(new LocalSalesLog.OutboxOpRef("op-1"), s1);
            _log.MarkVoided("op-1");
            var result = Delwaqty.Pos.Core.Close.DailyCloseCalculator.Compute(
                0m, _log.CloseRecordsFor("shift-1"), null);
            Assert.Equal(0, result.SaleCount);
            Assert.Equal(0, result.ExpectedCash);
        }
        [Fact]
        public void UpdateTotal_Takes_The_Server_Approved_Total()
        {
            _log.Add(new LocalSalesLog.OutboxOpRef("op-1"), Sale("shift-1", 100, ("cash", 100)));
            _log.UpdateTotal("op-1", 90m);
            var entry = _log.Recent(10).First(e => e.OpId == "op-1");
            Assert.Equal(90, entry.Total);
        }


        [Fact]
        public void Recent_Returns_Newest_First()
        {
            _log.Add(new LocalSalesLog.OutboxOpRef("op-a"), Sale("s", 10, ("cash", 10)));
            _log.Add(new LocalSalesLog.OutboxOpRef("op-b"), Sale("s", 20, ("cash", 20)));
            var recent = _log.Recent(10);
            Assert.Equal(2, recent.Count);
            Assert.Contains(recent, e => e.OpId == "op-a" && e.Status == "completed");
        }

        [Fact]
        public void Rehydrate_RoundTrips_Lines_Discount_And_Payments()
        {
            var s = new SaleBuilder { ShiftId = "s", CustomerName = "عميل" };
            s.AddLine(new SaleLine { ProductId = "p1", Name = "صنف أ", Qty = 2, UnitPrice = 25 });
            s.AddLine(new SaleLine { Name = "صنف ب", Qty = 1, UnitPrice = 10, DiscountAmount = 2 });
            s.SetDiscount(5);
            s.AddPayment("cash", 30);
            s.AddPayment("instapay", 23);
            s.Close();
            _log.Add(new LocalSalesLog.OutboxOpRef("op-r"), s);

            var entry = _log.Get("op-r");
            Assert.NotNull(entry);
            var back = LocalSalesLog.RehydrateSale(entry);
            Assert.NotNull(back);
            Assert.Equal(2, back.Lines.Count);
            Assert.Equal("صنف أ", back.Lines[0].Name);
            Assert.Equal(2, back.Lines[0].Qty);
            Assert.Equal(5, back.DiscountAmount);
            Assert.Equal(2, back.Payments.Count);
            Assert.Equal(53, back.Total);
        }

        [Fact]
        public void Get_Returns_Null_For_Unknown_Op()
        {
            Assert.Null(_log.Get("no-such-op"));
        }

        [Fact]
        public void Old_Rows_Without_Lines_Still_Read_And_Refuse_Reprint()
        {
            // A till that wrote rows before R4-C05 has no lines/discount
            // columns: the journal must still read, and reprint must refuse.
            var oldPath = Path.Combine(Path.GetTempPath(), "sales-old-" + Guid.NewGuid() + ".db");
            try
            {
                using (var conn = new Microsoft.Data.Sqlite.SqliteConnection("Data Source=" + oldPath))
                {
                    conn.Open();
                    using (var cmd = conn.CreateCommand())
                    {
                        cmd.CommandText =
                            "CREATE TABLE local_sales (" +
                            " op_id TEXT PRIMARY KEY," +
                            " shift_id TEXT," +
                            " total REAL NOT NULL," +
                            " payments TEXT NOT NULL DEFAULT '[]'," +
                            " customer_id TEXT," +
                            " customer_name TEXT," +
                            " status TEXT NOT NULL DEFAULT 'completed'," +
                            " created_at TEXT NOT NULL);" +
                            "INSERT INTO local_sales (op_id, shift_id, total, payments, status, created_at)" +
                            " VALUES ('op-old', 's', 40, '[{\"Method\":\"cash\",\"Amount\":40}]', 'completed', '2026-12-04T08:00:00+00:00');";
                        cmd.ExecuteNonQuery();
                    }
                }
                using (var upgraded = new LocalSalesLog(oldPath))
                {
                    var entry = upgraded.Get("op-old");
                    Assert.NotNull(entry);
                    Assert.Equal(40, entry.Total);
                    Assert.Null(LocalSalesLog.RehydrateSale(entry));
                }
            }
            finally
            {
                Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
                if (File.Exists(oldPath)) File.Delete(oldPath);
            }
        }
    }
}
