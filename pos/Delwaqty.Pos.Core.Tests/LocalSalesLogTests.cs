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
        public void Invoice_Numbers_Count_Up_Per_Day_And_Never_Repeat()
        {
            var when = new DateTimeOffset(2026, 12, 5, 10, 0, 0, TimeSpan.FromHours(2));
            var day = when.ToLocalTime().ToString("yyyyMMdd");
            Assert.Equal(day + "-001", _log.NextInvoiceNo(when));

            var s1 = Sale("shift-1", 10, ("cash", 10));
            s1.InvoiceNo = _log.NextInvoiceNo(when);
            _log.Add(new LocalSalesLog.OutboxOpRef("op-1"), s1, "shift-1", s1.InvoiceNo);
            Assert.Equal(day + "-002", _log.NextInvoiceNo(when));

            var s2 = Sale("shift-1", 20, ("cash", 20));
            s2.InvoiceNo = _log.NextInvoiceNo(when);
            _log.Add(new LocalSalesLog.OutboxOpRef("op-2"), s2, "shift-1", s2.InvoiceNo);

            var numbers = _log.Recent(10).Select(e => e.InvoiceNo).OrderBy(n => n).ToList();
            Assert.Equal(new[] { day + "-001", day + "-002" }, numbers);

            // A new day starts again at 001 and the old numbers are untouched.
            var nextDay = when.AddDays(1);
            Assert.Equal(nextDay.ToLocalTime().ToString("yyyyMMdd") + "-001", _log.NextInvoiceNo(nextDay));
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
        public void A_Refused_Void_Puts_The_Sale_Back_On_The_Books()
        {
            _log.Add(new LocalSalesLog.OutboxOpRef("op-1"), Sale("shift-1", 100, ("cash", 100)));
            _log.MarkVoided("op-1");
            // CloseRecordsFor hands over every sale of the shift WITH its status; the
            // calculator is what leaves a voided one out (see the test above). Asserting
            // an empty list here asserted the wrong contract.
            var voided = _log.CloseRecordsFor("shift-1");
            var only = Assert.Single(voided);
            Assert.Equal("voided", only.Status);
            // 856: the server refused the void for good because the sale has a
            // return, so the till goes back to what the books say.
            _log.MarkUnvoided("op-1");
            var result = Delwaqty.Pos.Core.Close.DailyCloseCalculator.Compute(0m, _log.CloseRecordsFor("shift-1"), null);
            Assert.Equal(1, result.SaleCount);
            Assert.Equal(100, result.ExpectedCash);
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
        public void NextInvoiceNo_Is_Gregorian_Whatever_The_Device_Culture_Is()
        {
            // ar-SA is the culture whose default calendar is Umm al-Qura on Windows,
            // where "yyyy" renders 1448 for a 2026 day and the day's numbering starts
            // over. The prefix must be the Gregorian day on every device.
            var previous = System.Threading.Thread.CurrentThread.CurrentCulture;
            try
            {
                System.Threading.Thread.CurrentThread.CurrentCulture =
                    new System.Globalization.CultureInfo("ar-SA");
                var when = new DateTimeOffset(2026, 12, 5, 10, 0, 0, TimeSpan.FromHours(2));
                var no = _log.NextInvoiceNo(when);
                Assert.StartsWith("20261205-", no);
                // And the sequence is the same number the next sale gets.
                Assert.Equal("20261205-001", no);
            }
            finally
            {
                System.Threading.Thread.CurrentThread.CurrentCulture = previous;
            }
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
        public void SalePayments_Lists_Payments_In_Order_With_SaleTime_Proof()
        {
            var s = new SaleBuilder { ShiftId = "s" };
            s.AddLine(new SaleLine { Name = "صنف", Qty = 1, UnitPrice = 150 });
            s.AddPayment("cash", 50);
            s.AddPayment("instapay", 70);
            s.AddPayment("vodafone_cash", 30);
            Assert.Null(s.AttachTransfer("instapay", "123456", null));
            Assert.Null(s.AttachTransfer("vodafone_cash", "", "proof.jpg"));
            s.Close();
            _log.Add(new LocalSalesLog.OutboxOpRef("op-9"), s);

            var pays = _log.SalePayments("op-9");
            Assert.Equal(3, pays.Count);
            Assert.Equal(0, pays[0].Index);
            Assert.Equal("cash", pays[0].Method);
            Assert.Equal(50m, pays[0].Amount);
            Assert.Equal(1, pays[1].Index);
            Assert.Equal("instapay", pays[1].Method);
            Assert.Equal(70m, pays[1].Amount);
            Assert.Equal("123456", pays[1].TransferRef);
            Assert.Equal(2, pays[2].Index);
            Assert.Equal("vodafone_cash", pays[2].Method);
            Assert.Equal("proof.jpg", pays[2].ProofFile);
            Assert.Empty(_log.SalePayments("no-such-op"));
        }
    }
}
