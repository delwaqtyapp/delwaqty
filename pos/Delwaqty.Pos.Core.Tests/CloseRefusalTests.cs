using System;
using System.IO;
using System.Linq;
using System.Net.Http;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// A close the server refuses for good has to leave the queue. Before this test,
    /// cashier_daily_close answering {"ok":false,"reason":"SHIFT_NOT_OPEN"} left the
    /// close pending on every flush; the shift boundary it set then held every later
    /// shift_open - and every sale of those shifts - off the wire, silently, for the
    /// rest of the night. The till kept selling; nothing reached the server.
    /// </summary>
    public class CloseRefusalTests : IDisposable
    {
        private readonly string _path =
            Path.Combine(Path.GetTempPath(), "closeref-" + Guid.NewGuid().ToString("N") + ".db");

        public void Dispose()
        {
            Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
            if (File.Exists(_path)) File.Delete(_path);
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Close_The_Server_Always_Refuses_Leaves_The_Queue_And_Unblocks_The_Next_Open()
        {
            var openA = OutboxPayloads.ShiftOpen(100m);
            var closeA = OutboxPayloads.DailyClose(openA.OpId, 500m);
            var openB = OutboxPayloads.ShiftOpen(50m);

            var stub = new StubHandler()
                .Ok("{\"ok\":true,\"results\":[{\"op_id\":\"" + openA.OpId + "\",\"ok\":true,\"shift_id\":\"srv-A\"}]}")
                .Ok("{\"ok\":false,\"reason\":\"SHIFT_NOT_OPEN\"}")
                .Ok("{\"ok\":true,\"results\":[{\"op_id\":\"" + openB.OpId + "\",\"ok\":true,\"shift_id\":\"srv-B\"}]}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));

            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(openA); store.Enqueue(closeA); store.Enqueue(openB);
                var engine = new SyncEngine(store, client, "m-1");
                var res = await engine.FlushAsync();

                // Out of the retry queue, keeping the server's own reason.
                Assert.Single(res.Rejected);
                Assert.Equal("rpc:daily_close", res.Rejected[0].Type);
                Assert.Equal("SHIFT_NOT_OPEN", res.Rejected[0].Reason);
                Assert.Equal(1, store.RejectedCount());
                // NOT a refusal. cashier_daily_close matches closed_at IS NULL, so a close
                // the server already applied and whose reply was lost answers exactly the
                // same SHIFT_NOT_OPEN. The row says unconfirmed, and the owner is sent to
                // the shift log instead of being told his cash close failed.
                Assert.Equal(PushRejection.KindUnconfirmed, store.Rejected(10)[0].Kind);
                Assert.DoesNotContain(store.Pending(10), o => o.OpId == closeA.OpId);
                // A refusal the server repeats is not a failure and is not retried.
                Assert.Equal(0, res.Failed);

                // The next shift open goes up in the same flush, and maps.
                Assert.Contains(stub.Requests, r => r.Body != null && r.Body.Contains(openB.OpId));
                Assert.Equal("srv-B", store.GetServerId("shift", openB.OpId));
                Assert.Equal(2, res.Synced);
                Assert.Equal(0, res.Blocked);
            }
        }
    }
}
