using System;
using System.IO;
using System.Net.Http;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// A sale refused because the price the SERVER resolved from the catalog is not a finite
    /// number. Nobody at the till can fix that number, so the refusal must not be terminal:
    /// the op stays in the queue and the first flush after the catalog is corrected books it.
    /// This test is the proof of that sentence - without it, "it lands by itself" is a claim.
    /// </summary>
    public class CatalogPriceRetryTests : IDisposable
    {
        private readonly string _path = Path.Combine(Path.GetTempPath(), "catalog-" + Guid.NewGuid().ToString("N") + ".db");
        public void Dispose() { Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); if (File.Exists(_path)) File.Delete(_path); }

        private static OutboxOp Sale()
        {
            var sale = new SaleBuilder { ShiftId = "shift-1" };
            sale.AddLine(new SaleLine { Name = "كونتافيفير", Qty = 1, UnitPrice = 25 });
            sale.AddPayment("cash", 25);
            sale.Close();
            return OutboxPayloads.Sale(sale);
        }

        [Fact]
        public async Task A_Catalog_Price_Refusal_Stays_In_The_Queue_And_Lands_When_The_Price_Is_Fixed()
        {
            var op = Sale();
            var refused = "{\"ok\":true,\"results\":[{\"op_id\":\"" + op.OpId +
                          "\",\"ok\":false,\"reason\":\"CATALOG_PRICE_UNUSABLE:كونتافيفير\"}]}";
            var accepted = "{\"ok\":true,\"results\":[{\"op_id\":\"" + op.OpId +
                           "\",\"ok\":true,\"sale_id\":\"srv-1\"}]}";
            var stub = new StubHandler().Ok(refused).Ok(accepted);
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));

            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(op);
                var engine = new SyncEngine(store, client, "m-1");

                var first = await engine.FlushAsync();
                Assert.Equal(1, first.Failed);
                Assert.Empty(first.Rejected);
                Assert.Equal(1, store.PendingCount());   // still queued, not dropped
                Assert.Equal(0, store.RejectedCount());  // and not recorded as a refusal

                // The owner corrects the catalog price; the next flush sends it again.
                var second = await engine.FlushAsync();
                Assert.Equal(1, second.Synced);
                Assert.Equal(0, store.PendingCount());
                Assert.Equal(2, stub.Requests.Count);
            }
        }

        [Fact]
        public void The_Refusal_Is_Not_Terminal_But_Its_Client_Price_Twin_Is()
        {
            Assert.False(PushRejection.IsTerminal("sale", "CATALOG_PRICE_UNUSABLE:كونتافيفير"));
            Assert.True(PushRejection.IsTerminal("sale", "NON_FINITE_PRICE:كونتافيفير"));
        }
    }
}
