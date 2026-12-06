using System;
using System.IO;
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
                    Assert.False(ShiftAdoption.ShouldAdopt("srv-S", null, store));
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
                    Assert.True(ShiftAdoption.ShouldAdopt("srv-other", null, store));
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
                    Assert.False(ShiftAdoption.ShouldAdopt(serverShift, null, store));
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
                    Assert.True(ShiftAdoption.ShouldAdopt(serverShift, null, store));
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
                    Assert.False(ShiftAdoption.ShouldAdopt(serverShift, null, store));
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
                    Assert.True(ShiftAdoption.ShouldAdopt(other, null, store));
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
                    Assert.False(ShiftAdoption.ShouldAdopt(serverShift, null, store));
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
                    Assert.False(ShiftAdoption.ShouldAdopt(null, null, store));
                    Assert.False(ShiftAdoption.ShouldAdopt("", null, store));
                    Assert.False(ShiftAdoption.ShouldAdopt(Guid.NewGuid().ToString(),
                        Guid.NewGuid().ToString(), store));
                    Assert.True(ShiftAdoption.ShouldAdopt(Guid.NewGuid().ToString(), null, store));
                }
            }
            finally { File.Delete(path); }
        }
    }
}
