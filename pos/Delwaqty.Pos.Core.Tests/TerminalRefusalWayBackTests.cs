using System;
using System.Collections;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.CompilerServices;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The owner's rule, 8 December: a sale that has been taken must reach the shop's
    /// books. No code path may take money from a customer and leave a bill that cannot
    /// reach the shop's records and cannot be cleared.
    ///
    /// The server can still refuse a sale after the till has recorded it - that is what
    /// the terminal refusals are - so every one of them needs a clearing path the person
    /// at the till can reach. Today there is none: rejected_at is set and never cleared
    /// anywhere in pos/, so a refused sale sits on the device forever, and the shop's
    /// books never see money the shop actually took.
    ///
    /// Both tests below are written against the shape the fix has to have, and both use
    /// reflection on purpose: they compile against today's code and fail on an assertion
    /// with a sentence that says what is missing, instead of failing to compile. The same
    /// two tests then pass unchanged once the clearing path exists - a test edited in the
    /// same commit as its fix proves nothing about the fix.
    ///
    /// They read the terminal set from PushRejection itself rather than carrying a copy
    /// of it, so when the payment guard adds its codes the enumeration grows with them and
    /// this file does not need editing. A hand-written list here would be the same
    /// copy-standing-in-for-the-committed-thing that keeps costing us.
    /// </summary>
    public class TerminalRefusalWayBackTests : IDisposable
    {
        private readonly string _path = Path.Combine(Path.GetTempPath(), "outbox-wayback-" + Guid.NewGuid() + ".db");

        public void Dispose()
        {
            Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
            if (File.Exists(_path)) File.Delete(_path);
        }

        private static MethodInfo RequeueMethod()
        {
            var m = typeof(OutboxStore).GetMethod("Requeue", new[] { typeof(string) });
            Assert.True(m != null,
                "OutboxStore has no way to put a refused op back in the queue. A sale refused for good stays " +
                "on the till and never reaches the shop's books, which is the defect the owner ruled against.");
            return m;
        }

        [Fact]
        public void A_Refused_Op_Goes_Back_Where_It_Was_Not_To_The_Tail()
        {
            using (var store = new OutboxStore(_path))
            {
                var first = OutboxPayloads.BulkPricePct(10);
                var refused = OutboxPayloads.SaleVoid("sale-1", "خطأ في الإدخال");
                var later = OutboxPayloads.BulkPricePct(20);
                store.Enqueue(first);
                store.Enqueue(refused);
                store.Enqueue(later);

                store.MarkRejected(refused.OpId, PushRejection.SaleHasReturns, DateTimeOffset.UtcNow);
                Assert.Equal(2, store.PendingCount());
                Assert.Equal(1, store.RejectedCount());

                var requeue = RequeueMethod();
                Assert.True((bool)requeue.Invoke(store, new object[] { refused.OpId }),
                    "Requeue said there was nothing to put back for an op that is refused");
                Assert.Equal(3, store.PendingCount());
                Assert.Equal(0, store.RejectedCount());

                // Back at its own place in the queue. A sale that rejoins at the tail lands
                // after everything rung up since, and the shift totals go wrong in a way
                // nobody traces back to the requeue.
                var order = store.Pending(10).Select(o => o.OpId).ToList();
                Assert.Equal(3, order.Count);
                Assert.Equal(refused.OpId, order[1]);
            }
        }

        [Fact]
        public void Every_Terminal_Refusal_Code_Has_A_Clearing_Path()
        {
            var prop = typeof(PushRejection).GetProperty("TerminalRefusals",
                BindingFlags.Public | BindingFlags.Static);
            Assert.True(prop != null,
                "PushRejection does not expose the terminal set as a list, so nothing can enumerate the refusals " +
                "that need a way back. IsTerminal's rules are the set; they have to be readable as data for the " +
                "rule to be enforceable.");

            var entries = ((IEnumerable)prop.GetValue(null)).Cast<object>().ToList();
            Assert.True(entries.Count > 0, "the terminal set is empty, so this test would pass on nothing");

            var requeue = RequeueMethod();
            foreach (var entry in entries)
            {
                var tuple = (ITuple)entry;
                var opType = (string)tuple[0];
                var reason = (string)tuple[1];
                Assert.True(PushRejection.IsTerminal(opType, reason),
                    "the terminal set lists " + opType + "/" + reason + " but IsTerminal does not call it terminal");

                using (var store = new OutboxStore(Path.Combine(Path.GetTempPath(),
                           "outbox-wayback-" + Guid.NewGuid() + ".db")))
                {
                    var op = OutboxPayloads.BulkPricePct(5);
                    store.Enqueue(op);
                    store.MarkRejected(op.OpId, reason, DateTimeOffset.UtcNow);
                    // Not IsPending: that answers "not synced", and a refused op is still
                    // unsynced - which is exactly why the bill sits on the device. What has
                    // to be true is that the op has left the RETRY queue, which is Pending().
                    Assert.DoesNotContain(store.Pending(50), o => o.OpId == op.OpId);
                    Assert.True((bool)requeue.Invoke(store, new object[] { op.OpId }),
                        opType + "/" + reason + " has no clearing path: the bill is on the till and cannot be sent again");
                    Assert.Contains(store.Pending(50), o => o.OpId == op.OpId);
                }
            }
        }
    }
}
