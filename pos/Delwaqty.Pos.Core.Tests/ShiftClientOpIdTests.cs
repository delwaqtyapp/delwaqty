using System;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text.Json;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// A sale has to name its shift in a form the server can match, and until now the only name it
    /// carried was rewritten out from under it.
    ///
    /// The payload's shift_id starts as this till's local shift id - the shift_open op id - and the
    /// sync engine swaps it for the server id the moment the open is acknowledged. A sale queued
    /// offline is pushed while the swap has not happened, so the server receives an id it has never
    /// seen, cannot match it to any pos_shifts row, and falls back to resolving by cashier and
    /// timestamp. With two tills open on one cashier login at that instant, that fallback has to
    /// refuse rather than pick one, and the merchant is told their shift is unknown.
    ///
    /// So the sale carries the shift's client op id as well, in a field the swap never touches: the
    /// server stores that exact value as pos_shifts.client_op_id, which has been unique per
    /// merchant since 340. This test pins both halves - the field is on the wire, and the swap
    /// leaves it alone while still rewriting shift_id. Without the second half the field would be
    /// correct only until the shift synced, which is the half of the problem that already worked.
    ///
    /// Not proven here: the server reading it. That is 1149, and this test would still pass if 1149
    /// never landed - the payload field is ignored by a server that does not know it.
    /// </summary>
    public class ShiftClientOpIdTests : IDisposable
    {
        private readonly string _path =
            Path.Combine(Path.GetTempPath(), "shiftop-" + Guid.NewGuid().ToString("N") + ".db");

        public void Dispose()
        {
            Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
            if (File.Exists(_path)) File.Delete(_path);
        }

        [Fact]
        public async System.Threading.Tasks.Task The_Pushed_Sale_Names_The_Shift_By_Its_Op_Id_And_The_Swap_Leaves_That_Field_Alone()
        {
            var open = OutboxPayloads.ShiftOpen(0m);

            // The offline shape: the sale knows only the local id, which IS the shift_open op id.
            var sale = new SaleBuilder { ShiftId = open.OpId, ShiftClientOpId = open.OpId };
            sale.AddLine(new SaleLine { Name = "زيت", Qty = 0.5m, UnitPrice = 100m, IsWeightBased = true });
            var saleOp = OutboxPayloads.Sale(sale);

            var stub = new StubHandler()
                .Ok("{\"ok\":true,\"results\":[{\"op_id\":\"" + open.OpId + "\",\"ok\":true,\"shift_id\":\"srv-A\"}]}")
                .Ok("{\"ok\":true,\"results\":[{\"op_id\":\"" + saleOp.OpId + "\",\"ok\":true,\"sale_id\":\"sale-1\"}]}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));

            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(open);
                store.Enqueue(saleOp);
                var engine = new SyncEngine(store, client, "m-1");

                await engine.FlushAsync();
                // The open is pushed alone, so the sale may need the next flush to go up.
                if (store.Pending(10).Any(o => o.OpId == saleOp.OpId)) await engine.FlushAsync();

                var body = stub.Requests
                    .Select(r => r.Body)
                    .FirstOrDefault(b => b != null && b.Contains(saleOp.OpId));
                Assert.NotNull(body);

                using (var doc = JsonDocument.Parse(body))
                {
                    var op = doc.RootElement.GetProperty("p_ops").EnumerateArray()
                        .First(e => e.GetProperty("op_id").GetString() == saleOp.OpId);
                    var payload = op.GetProperty("payload");

                    // The swap happened: the server's own id, not the op id.
                    Assert.Equal("srv-A", payload.GetProperty("shift_id").GetString());
                    // And the name that existed offline survived it untouched.
                    Assert.Equal(open.OpId, payload.GetProperty("shift_client_op_id").GetString());
                }
            }
        }
    }
}
