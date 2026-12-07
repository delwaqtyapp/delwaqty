using System;
using System.IO;
using System.Linq;
using System.Net.Http;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// 856: a void the server refuses because the sale has a return must stop
    /// retrying. A refused write that keeps retrying forever is worse than one
    /// that says so once, and the till must be able to tell the owner in Arabic.
    ///
    /// Dropping the terminal branch of PushRejection.IsTerminal (proven on a throwaway
    /// branch, then deleted) fails three of these, and each failure is a shop problem,
    /// not a test problem:
    ///   - the refused void stays in the queue and is sent again on every flush: a till
    ///     stuck on an operation that touches money, and a second attempt at a void the
    ///     server has already refused;
    ///   - the cashier reads the generic "the server refused it" line instead of being
    ///     told the invoice has a return and to cancel that first, so the sale stays
    ///     wrong on the screen and the cashier has to guess;
    ///   - the terminal case itself fails, which is the only reason the other two are
    ///     ever noticed.
    /// If someone removes that branch again, those three are the consequences.
    /// </summary>
    public class PushRejectionTests : IDisposable
    {
        private readonly string _path = Path.Combine(Path.GetTempPath(), "outbox-rej-" + Guid.NewGuid() + ".db");

        public void Dispose()
        {
            Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
            if (File.Exists(_path)) File.Delete(_path);
        }

        [Fact]
        public void Only_A_Void_Of_A_Returned_Sale_Is_Terminal()
        {
            Assert.True(PushRejection.IsTerminal("sale_void", "SALE_HAS_RETURNS"));
            // Same code on a different op, an unknown code on the void, and a
            // missing reason all keep retrying: those can still land later.
            Assert.False(PushRejection.IsTerminal("sale", "SALE_HAS_RETURNS"));
            Assert.False(PushRejection.IsTerminal("sale_void", "SALE_NOT_FOUND"));
            Assert.False(PushRejection.IsTerminal("sale_void", "CUSTOMER_UNRESOLVED"));
            Assert.False(PushRejection.IsTerminal("sale_void", null));
            Assert.False(PushRejection.IsTerminal("sale_void", ""));
        }

        [Fact]
        public void The_Owner_Reads_What_To_Do_Not_A_Status_Code()
        {
            var text = PushRejection.Arabic("sale_void", "SALE_HAS_RETURNS");
            Assert.Contains("سجل المرتجعات", text);
            Assert.Contains("الفاتورة", text);
            Assert.DoesNotContain("SALE_HAS_RETURNS", text);
            Assert.Matches("[\u0621-\u064A]", text);
            // A reason we do not recognise still says nothing was silently dropped.
            Assert.Contains("SALE_NOT_FOUND", PushRejection.Arabic("sale_void", "SALE_NOT_FOUND"));
        }

        [Fact]
        public void The_Close_Message_Does_Not_Tell_The_Owner_The_Close_Failed()
        {
            // SHIFT_NOT_OPEN is what a close the server already applied looks like once its
            // reply is lost. The old text told the owner the shift had not changed on the
            // server, which would have him write off a close that went through.
            var text = PushRejection.Arabic("rpc:daily_close", PushRejection.ShiftNotOpen);
            Assert.True(PushRejection.IsUnconfirmed("rpc:daily_close", PushRejection.ShiftNotOpen));
            Assert.Contains("سجل الورديات", text);
            Assert.DoesNotContain("لم تتغير على الخادم", text);
            // A sale void is still a plain refusal: nothing ambiguous about it.
            Assert.False(PushRejection.IsUnconfirmed("sale_void", PushRejection.SaleHasReturns));
        }

        [Fact]
        public void The_Void_Payload_Yields_The_Sale_It_Targets()
        {
            var op = OutboxPayloads.SaleVoid("sale-op-9", "سبب");
            Assert.Equal("sale-op-9", PushRejection.SaleOpIdOf(op.PayloadJson));
            Assert.Null(PushRejection.SaleOpIdOf("{\"payload\":{}}"));
            Assert.Null(PushRejection.SaleOpIdOf("not json"));
            Assert.Null(PushRejection.SaleOpIdOf(null));
        }

        [Fact]
        public void A_Cleared_Refusal_Returns_To_The_Queue_And_An_Unconfirmed_One_Does_Not()
        {
            using (var store = new OutboxStore(_path))
            {
                var refused = OutboxPayloads.SaleVoid("sale-1", "خطأ في الإدخال");
                var unconfirmed = OutboxPayloads.DailyClose("shift-1", 100m);
                store.Enqueue(refused);
                store.Enqueue(unconfirmed);
                store.MarkRejected(refused.OpId, "NON_POSITIVE_QTY:9f2c-11", DateTimeOffset.UtcNow);
                store.MarkUnconfirmed(unconfirmed.OpId, PushRejection.ShiftNotOpen, DateTimeOffset.UtcNow);
                Assert.Equal(0, store.PendingCount());
                Assert.Equal(2, store.RejectedCount());

                // The cashier dealt with the cause and asks for one more attempt.
                Assert.True(store.ClearRejection(refused.OpId));
                Assert.Equal(1, store.PendingCount());
                Assert.True(store.IsPending(refused.OpId));

                // A second press is a no-op, not a second queue entry.
                Assert.False(store.ClearRejection(refused.OpId));
                Assert.Equal(1, store.PendingCount());

                // A close the server answered SHIFT_NOT_OPEN is not retryable: the answer
                // cannot change, so a resend would turn "I cannot tell" into "try again".
                Assert.False(store.ClearRejection(unconfirmed.OpId));
                Assert.Equal(1, store.PendingCount());

                // What is left among refusals is the unconfirmed close, not the op the
                // cashier resent: clearing puts it back in the queue, it does not make it
                // look refused again.
                Assert.Equal(1, store.RejectedCount());
                Assert.Equal(unconfirmed.OpId, store.Rejected(10).Single().OpId);
            }
        }

        [Fact]
        public void A_Legacy_Refusal_Can_Be_Resent_Unless_It_Is_A_Close()
        {
            // Rows written before rejected_kind existed carry NULL in it. They are listed as
            // refusals, so they have to be resendable - except a close, where the server's
            // SHIFT_NOT_OPEN cannot be told apart from a close that landed.
            using (var store = new OutboxStore(_path))
            {
                var sale = OutboxPayloads.SaleVoid("sale-1", "خطأ في الإدخال");
                var close = OutboxPayloads.DailyClose("shift-1", 500m);
                store.Enqueue(sale);
                store.Enqueue(close);
                store.MarkRejected(sale.OpId, "SALE_HAS_RETURNS", DateTimeOffset.UtcNow);
                store.MarkRejected(close.OpId, PushRejection.ShiftNotOpen, DateTimeOffset.UtcNow);
                using (var raw = new Microsoft.Data.Sqlite.SqliteConnection("Data Source=" + _path))
                {
                    raw.Open();
                    using (var cmd = raw.CreateCommand())
                    {
                        cmd.CommandText = "UPDATE outbox SET rejected_kind = NULL;";
                        cmd.ExecuteNonQuery();
                    }
                }
                Assert.Equal(2, store.RejectedCount());

                Assert.True(store.ClearRejection(sale.OpId));
                Assert.Equal(1, store.PendingCount());          // back in the queue
                // The close stays refused: the list still holds it and a second press does
                // nothing, so it cannot be sent by a button that cannot tell what it is.
                Assert.False(store.ClearRejection(close.OpId));
                Assert.Equal(1, store.RejectedCount());
                Assert.Equal(close.OpId, store.Rejected(10).Single().OpId);
            }
        }

        [Fact]
        public void A_Refused_Void_Leaves_The_Queue_And_Is_Kept_With_Its_Reason()
        {
            using (var store = new OutboxStore(_path))
            {
                var keep = OutboxPayloads.BulkPricePct(10);
                var refused = OutboxPayloads.SaleVoid("sale-1", "خطأ في الإدخال");
                store.Enqueue(keep);
                store.Enqueue(refused);
                Assert.Equal(2, store.PendingCount());

                store.MarkRejected(refused.OpId, PushRejection.SaleHasReturns, DateTimeOffset.UtcNow);

                Assert.Equal(1, store.PendingCount());          // not waiting to upload any more
                Assert.Equal(1, store.RejectedCount());
                Assert.DoesNotContain(store.Pending(50), o => o.OpId == refused.OpId);
                var rej = store.Rejected(10)[0];
                Assert.Equal(refused.OpId, rej.OpId);
                Assert.Equal("sale_void", rej.Type);
                Assert.Equal(PushRejection.SaleHasReturns, rej.Reason);
                // The other op is untouched and still uploads.
                Assert.Contains(store.Pending(50), o => o.OpId == keep.OpId);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Terminal_Refusal_Is_Not_Sent_Again_On_The_Next_Flush()
        {
            var op = OutboxPayloads.SaleVoid("sale-1", "خطأ في الإدخال");
            var answer = "{\"ok\":true,\"results\":[{\"op_id\":\"" + op.OpId +
                         "\",\"ok\":false,\"reason\":\"SALE_HAS_RETURNS\"}]}";
            var stub = new StubHandler().Ok(answer);
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(op);
                var engine = new SyncEngine(store, client, "m-1");

                var first = await engine.FlushAsync();
                Assert.Single(first.Rejected);
                Assert.Equal("SALE_HAS_RETURNS", first.Rejected[0].Reason);
                Assert.Equal(0, first.Failed);                  // not a failure of this flush
                Assert.Empty(first.Failures);                   // and not reported twice
                Assert.Equal(0, store.PendingCount());
                Assert.Equal(1, store.RejectedCount());

                var second = await engine.FlushAsync();
                Assert.Equal(1, stub.Requests.Count);            // never sent a second time
                Assert.Empty(second.Rejected);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Retryable_Refusal_Stays_In_The_Queue()
        {
            var op = OutboxPayloads.SaleVoid("sale-1", "خطأ في الإدخال");
            var answer = "{\"ok\":true,\"results\":[{\"op_id\":\"" + op.OpId +
                         "\",\"ok\":false,\"reason\":\"SALE_NOT_FOUND\"}]}";
            var stub = new StubHandler().Ok(answer).Ok(answer);
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(op);
                var engine = new SyncEngine(store, client, "m-1");
                var res = await engine.FlushAsync();
                Assert.Empty(res.Rejected);
                Assert.Equal(1, res.Failed);
                Assert.Equal(1, store.PendingCount());           // still queued
                Assert.Equal(0, store.RejectedCount());
                await engine.FlushAsync();
                Assert.Equal(2, stub.Requests.Count);            // and retried
            }
        }

        [Fact]
        public void A_Refused_Op_Can_Never_Be_Deleted_By_Any_Cleanup()
        {
            using (var store = new OutboxStore(_path))
            {
                var op = OutboxPayloads.SaleVoid("sale-1", "سبب");
                store.Enqueue(op);
                store.MarkRejected(op.OpId, PushRejection.SaleHasReturns, DateTimeOffset.UtcNow);
            }
            // Whatever a future tidy-up looks like, this is the statement it would
            // run, and the data layer refuses it: a refused op is the only record
            // that the shop tried to cancel a sale and could not.
            using (var db = new Microsoft.Data.Sqlite.SqliteConnection("Data Source=" + _path))
            {
                db.Open();
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText = "DELETE FROM outbox WHERE rejected_at IS NOT NULL;";
                    var error = Assert.ThrowsAny<Microsoft.Data.Sqlite.SqliteException>(() => cmd.ExecuteNonQuery());
                    Assert.Contains("never deleted", error.Message);
                }
            }
        }

        [Fact]
        public void An_Older_Install_Gains_The_Rejected_Columns()
        {
            // An install created before 856: the outbox table without the columns.
            using (var db = new Microsoft.Data.Sqlite.SqliteConnection("Data Source=" + _path))
            {
                db.Open();
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText =
                        "CREATE TABLE outbox (op_id TEXT PRIMARY KEY, type TEXT NOT NULL, payload TEXT NOT NULL," +
                        " created_offline_at TEXT NOT NULL, attempts INTEGER NOT NULL DEFAULT 0," +
                        " synced INTEGER NOT NULL DEFAULT 0);";
                    cmd.ExecuteNonQuery();
                }
            }
            Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();

            using (var store = new OutboxStore(_path))
            {
                var op = OutboxPayloads.SaleVoid("sale-1", "سبب");
                store.Enqueue(op);
                store.MarkRejected(op.OpId, PushRejection.SaleHasReturns, DateTimeOffset.UtcNow);
                Assert.Equal(0, store.PendingCount());
                Assert.Equal(1, store.RejectedCount());
            }
        }
    }
}
