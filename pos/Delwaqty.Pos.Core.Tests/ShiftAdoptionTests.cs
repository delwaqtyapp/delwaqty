using System;
using System.IO;
using System.Linq;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// A shift the server still reports as open must not be adopted once this till has
    /// closed it. The guard that used to do this compared the op type against
    /// "daily_close", the till queues "rpc:daily_close", and so it never fired at all.
    /// The first test here is the one that keeps that from happening again: it asserts
    /// the name this helper matches against is the name the payload builder actually
    /// writes.
    /// </summary>
    public class ShiftAdoptionTests
    {
        private static string NewDbPath()
        {
            return Path.Combine(Path.GetTempPath(), "adopt-" + Guid.NewGuid().ToString("N") + ".db");
        }

        [Fact]
        public void The_Close_Op_Type_Is_The_One_The_Builder_Emits()
        {
            var op = OutboxPayloads.DailyClose(Guid.NewGuid().ToString(), 120m);
            Assert.Equal(ShiftAdoption.DailyCloseOpType, op.Type);
        }

        [Fact]
        public void An_Unacknowledged_Open_Blocks_Adopting_Any_Server_Shift()
        {
            // #729 review, the acknowledgment window: the server commits this till's
            // shift_open and answers with a server id, but the local->server map is
            // written only when the response is applied. A pull in that gap reads the
            // server's open shift S; the till has already queued its close under the
            // LOCAL id, so HasCloseOpFor(S) matches nothing - neither a payload carrying
            // S nor an id_map row. Adopting S puts the next sale on a shift the cashier
            // already closed and counted out of the drawer.
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var open = OutboxPayloads.ShiftOpen(100m);
                    store.Enqueue(open);
                    store.Enqueue(OutboxPayloads.DailyClose(open.OpId, 100m)); // keyed on the local id
                    Assert.False(ShiftAdoption.ShouldAdopt("srv-S", null, store, store.NextSyncSeq()));
                }
            }
            finally { File.Delete(path); }
        }

        [Fact]
        public void A_Settled_Open_With_No_Close_Still_Adopts_The_Servers_Shift()
        {
            // The refusal above must not freeze adoption for a till whose own opening is
            // settled: no pending open, no close, so the server's open shift is taken.
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var open = OutboxPayloads.ShiftOpen(100m);
                    store.Enqueue(open);
                    store.MarkSynced(open.OpId);
                    store.SetServerId("shift", open.OpId, "srv-own");
                    Assert.True(ShiftAdoption.ShouldAdopt("srv-other", null, store, store.NextSyncSeq()));
                }
            }
            finally { File.Delete(path); }
        }

        [Fact]
        public void A_Queued_Close_Blocks_Adopting_That_Shift()
        {
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var serverShift = Guid.NewGuid().ToString();
                    store.Enqueue(OutboxPayloads.DailyClose(serverShift, 100m));
                    Assert.False(ShiftAdoption.ShouldAdopt(serverShift, null, store, store.NextSyncSeq()));
                }
            }
            finally { File.Delete(path); }
        }

        [Fact]
        public void A_Rejected_Close_Does_Not_Veto_Adopting_The_Shift_The_Server_Still_Reports_Open()
        {
            // The server refused this close for good ("SHIFT_NOT_OPEN" on every retry):
            // the close never happened, so the server's word about that shift wins and
            // the till takes it back. Vetoing here would leave the cashier holding a
            // shift the till cannot close and cannot replace.
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var serverShift = Guid.NewGuid().ToString();
                    var op = OutboxPayloads.DailyClose(serverShift, 100m);
                    store.Enqueue(op);
                    store.MarkRejected(op.OpId, "SHIFT_NOT_OPEN", DateTimeOffset.UtcNow);
                    Assert.True(ShiftAdoption.ShouldAdopt(serverShift, null, store, store.NextSyncSeq()));
                }
            }
            finally { File.Delete(path); }
        }


        [Fact]
        public void A_Close_Refused_After_The_Pull_Was_Requested_Blocks_That_Snapshot()
        {
            // The refusal is newer than the snapshot. A pull issued before the server
            // answered SHIFT_NOT_OPEN may still list the shift as open, and that view is
            // older than the refusal: adopting it puts the next sale on a shift the
            // server has already closed, outside its close totals. The rejected row no
            // longer vetoes adoption for good - a pull issued after the refusal must be
            // free to adopt - so the ordering is what has to be checked.
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var serverShift = Guid.NewGuid().ToString();
                    var op = OutboxPayloads.DailyClose(serverShift, 100m);
                    store.Enqueue(op);
                    // The pull's order value, taken as the request goes out. The refusal
                    // takes the next one: it was recorded after that request.
                    var pullSeq = store.NextSyncSeq();
                    store.MarkRejected(op.OpId, PushRejection.ShiftNotOpen, DateTimeOffset.UtcNow);

                    Assert.False(ShiftAdoption.ShouldAdopt(serverShift, null, store, pullSeq));
                    // A caller carrying no order value at all counts as older than any
                    // refusal: refusing costs one tap, adopting a closed shift costs money.
                    Assert.False(ShiftAdoption.ShouldAdopt(serverShift, null, store, 0));

                    // A pull issued after the refusal carries a view newer than the
                    // refusal, so the server's word about the shift wins.
                    Assert.True(ShiftAdoption.ShouldAdopt(serverShift, null, store, store.NextSyncSeq()));
                }
            }
            finally { File.Delete(path); }
        }

        [Fact]
        public void A_Backward_Clock_Step_Cannot_Make_A_Stale_Pull_Look_Newer_Than_The_Refusal()
        {
            // CodeRabbit on 303e0a39c: the request time and the refusal time both came from
            // the Windows clock, so a backward step larger than the real gap between them
            // made a pull requested BEFORE the refusal look newer than it, and ApplyPullUi
            // reopened a shift the server had refused to close - the cashier then counts
            // into a drawer the server considers closed. The order comes from the till's own
            // counter now, so the clock cannot reorder the two.
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var serverShift = Guid.NewGuid().ToString();
                    var op = OutboxPayloads.DailyClose(serverShift, 100m);
                    store.Enqueue(op);
                    var pullSeq = store.NextSyncSeq();
                    // The clock steps back an hour before the refusal is recorded, so the
                    // refusal's wall-clock time is EARLIER than the request's.
                    store.MarkRejected(op.OpId, PushRejection.ShiftNotOpen,
                        DateTimeOffset.UtcNow.AddHours(-1));
                    Assert.False(ShiftAdoption.ShouldAdopt(serverShift, null, store, pullSeq));
                }
            }
            finally { File.Delete(path); }
        }

        [Fact]
        public void A_Legacy_Refused_Close_Still_Blocks_A_Caller_With_No_Order_Value()
        {
            // Rows written before the counter existed carry rejected_seq NULL. MAX over a
            // NULL-only set is NULL, which reads as "no refusal at all" and lets a caller
            // with no order value (zero) adopt the shift - the opposite of what the method
            // documents. COALESCE counts a legacy refusal as zero, so zero stays blocked.
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var serverShift = Guid.NewGuid().ToString();
                    var op = OutboxPayloads.DailyClose(serverShift, 100m);
                    store.Enqueue(op);
                    store.MarkRejected(op.OpId, PushRejection.ShiftNotOpen, DateTimeOffset.UtcNow);
                    using (var db = new Microsoft.Data.Sqlite.SqliteConnection("Data Source=" + path + ";Pooling=False"))
                    {
                        db.Open();
                        using (var cmd = db.CreateCommand())
                        {
                            cmd.CommandText = "UPDATE outbox SET rejected_seq = NULL;";
                            cmd.ExecuteNonQuery();
                        }
                    }
                    Assert.False(ShiftAdoption.ShouldAdopt(serverShift, null, store, 0));
                    // A real request always carries at least 1, and it is newer than a
                    // refusal from before the counter existed.
                    Assert.True(ShiftAdoption.ShouldAdopt(serverShift, null, store, store.NextSyncSeq()));
                }
            }
            finally { File.Delete(path); }
        }

        [Fact]
        public void Order_Values_Are_Never_Handed_Out_Twice()
        {
            // The pull path takes a value on the UI thread and the refusal path on a
            // thread-pool continuation, both on the same connection. Read-then-write in two
            // calls let two callers share a number, and two events sharing an order value is
            // the end of the ordering this counter exists for.
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var seen = new System.Collections.Concurrent.ConcurrentBag<long>();
                    System.Threading.Tasks.Parallel.For(0, 100, _ => seen.Add(store.NextSyncSeq()));
                    var values = seen.ToArray();
                    Assert.Equal(100, values.Distinct().Count());
                    Assert.Equal(1, values.Min());
                    Assert.Equal(100, values.Max());
                }
            }
            finally { File.Delete(path); }
        }

        [Fact]
        public void An_Acknowledged_Close_Still_Blocks_Adopting_That_Shift()
        {
            // The bug CodeRabbit found: once the close reached the server it left the
            // pending queue, and the old check only looked at pending ops. A pull
            // response captured before the close could then adopt the shift back.
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var serverShift = Guid.NewGuid().ToString();
                    var op = OutboxPayloads.DailyClose(serverShift, 100m);
                    store.Enqueue(op);
                    store.MarkSynced(op.OpId);
                    Assert.False(ShiftAdoption.ShouldAdopt(serverShift, null, store, store.NextSyncSeq()));
                }
            }
            finally { File.Delete(path); }
        }

        [Fact]
        public void A_Close_Of_Another_Shift_Does_Not_Block()
        {
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    store.Enqueue(OutboxPayloads.DailyClose(Guid.NewGuid().ToString(), 100m));
                    var other = Guid.NewGuid().ToString();
                    Assert.True(ShiftAdoption.ShouldAdopt(other, null, store, store.NextSyncSeq()));
                }
            }
            finally { File.Delete(path); }
        }

        [Fact]
        public void A_Close_Queued_Under_The_Local_Id_Blocks_Through_The_Id_Map()
        {
            // A close queued offline carries the local shift id until the shift_open op
            // syncs and the payload is swapped. The server reports the server id, so the
            // match has to go through the map as well.
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var localShift = Guid.NewGuid().ToString();
                    var serverShift = Guid.NewGuid().ToString();
                    store.Enqueue(OutboxPayloads.DailyClose(localShift, 100m));
                    store.SetServerId("shift", localShift, serverShift);
                    Assert.False(ShiftAdoption.ShouldAdopt(serverShift, null, store, store.NextSyncSeq()));
                }
            }
            finally { File.Delete(path); }
        }

        [Fact]
        public void No_Server_Shift_Or_An_Open_Local_Shift_Adopts_Nothing()
        {
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    Assert.False(ShiftAdoption.ShouldAdopt(null, null, store, store.NextSyncSeq()));
                    Assert.False(ShiftAdoption.ShouldAdopt("", null, store, store.NextSyncSeq()));
                    Assert.False(ShiftAdoption.ShouldAdopt(Guid.NewGuid().ToString(),
                        Guid.NewGuid().ToString(), store, store.NextSyncSeq()));
                    Assert.True(ShiftAdoption.ShouldAdopt(Guid.NewGuid().ToString(), null, store, store.NextSyncSeq()));
                }
            }
            finally { File.Delete(path); }
        }
    }
}
