using System;
using System.Collections.Generic;
using System.IO;
using System.Net.Http;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The close screen's cause lines. The point of them: a difference between two totals with
    /// no reason reads to a shopkeeper as the app losing money, and the line has to name the
    /// bill, say it did not go up, and say whose job the fix is - with no code in it.
    /// </summary>
    public class CloseCauseLinesTests : IDisposable
    {
        private readonly string _path = Path.Combine(Path.GetTempPath(), "cause-" + Guid.NewGuid().ToString("N") + ".db");
        public void Dispose() { Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); if (File.Exists(_path)) File.Delete(_path); }

        [Fact]
        public void A_Catalog_Price_Bill_Is_Named_With_The_Owners_Job_And_No_Code()
        {
            var lines = CloseCauseLines.Build(new List<OutstandingOp>
            {
                new OutstandingOp { OpId = "ab12cd34ef56", Type = "sale",
                                    Reason = "CATALOG_PRICE_UNUSABLE:كونتافيفير" },
            });
            Assert.Single(lines);
            var line = lines[0];
            Assert.Contains("#ab12cd34", line);          // which bill
            Assert.Contains("لسه ما اترفعتش للنظام", line); // what happened, in his words
            Assert.Contains("صاحب المحل", line);          // whose job it is
            Assert.DoesNotContain("CATALOG", line);       // no code on his screen
            Assert.DoesNotContain("الخادم", line);        // and no server either
        }

        [Fact]
        public void A_Void_Is_Named_As_A_Cancellation_And_A_Client_Price_As_His_To_Fix()
        {
            var lines = CloseCauseLines.Build(new List<OutstandingOp>
            {
                new OutstandingOp { OpId = "11223344aabb", Type = "sale_void", Reason = "NON_FINITE_QTY:x" },
            });
            Assert.Contains("إلغاء الفاتورة #11223344", lines[0]);
            Assert.Contains("صحّحها", lines[0]);
        }

        [Fact]
        public void Nothing_Waiting_Prints_Nothing()
        {
            Assert.Empty(CloseCauseLines.Build(new List<OutstandingOp>()));
            Assert.Equal("", CloseCauseLines.Block(null));
        }

        [Fact]
        public async Task A_Flush_That_Fails_On_The_Catalog_Price_Leaves_The_Reason_Behind()
        {
            var sale = new SaleBuilder { ShiftId = "shift-1" };
            sale.AddLine(new SaleLine { Name = "كونتافيفير", Qty = 1, UnitPrice = 25 });
            sale.AddPayment("cash", 25);
            sale.Close();
            var op = OutboxPayloads.Sale(sale);
            var answer = "{\"ok\":true,\"results\":[{\"op_id\":\"" + op.OpId +
                         "\",\"ok\":false,\"reason\":\"CATALOG_PRICE_UNUSABLE:كونتافيفير\"}]}";
            var stub = new StubHandler().Ok(answer);
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(op);
                await new SyncEngine(store, new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub)), "m-1")
                    .FlushAsync();
                var waiting = store.OutstandingWithReason();
                Assert.Single(waiting);
                Assert.Equal("CATALOG_PRICE_UNUSABLE:كونتافيفير", waiting[0].Reason);
            }
        }

        [Fact]
        public void The_Store_Keeps_The_Reason_And_Stops_Showing_It_Once_The_Op_Goes()
        {
            using (var store = new OutboxStore(_path))
            {
                var sale = new SaleBuilder { ShiftId = "shift-1" };
                sale.AddLine(new SaleLine { Name = "كونتافيفير", Qty = 1, UnitPrice = 25 });
                sale.AddPayment("cash", 25);
                sale.Close();
                var op = OutboxPayloads.Sale(sale);
                store.Enqueue(op);
                Assert.Empty(store.OutstandingWithReason());   // nothing failed yet

                store.SetLastReason(op.OpId, "CATALOG_PRICE_UNUSABLE:كونتافيفير");
                var waiting = store.OutstandingWithReason();
                Assert.Single(waiting);
                Assert.Equal("sale", waiting[0].Type);

                store.MarkSynced(op.OpId);
                Assert.Empty(store.OutstandingWithReason());   // it went; the line goes too
            }
        }
    }
}
