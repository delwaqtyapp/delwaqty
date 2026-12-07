using System;
using System.IO;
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

        [Fact]
        public void A_Sale_Refused_For_A_Line_That_Is_Not_A_Sale_Is_Terminal()
        {
            // 1080: the server refuses the whole op and will refuse it the same way on
            // every retry. The reason carries a detail after the first colon, so the code
            // is what decides.
            Assert.True(PushRejection.IsTerminal("sale", "NON_POSITIVE_QTY:9f2c-11"));
            Assert.True(PushRejection.IsTerminal("sale", "MISSING_CLIENT_PRICE:ghost"));
            Assert.True(PushRejection.IsTerminal("sale", "NEGATIVE_CLIENT_PRICE:ghost"));
            Assert.True(PushRejection.IsTerminal("sale", "NON_POSITIVE_QTY"));
            // Same code on another op type, an unknown code on a sale, a code that merely
            // starts with one of these, and no reason at all all keep retrying: those can
            // still land later, and dropping a write the server might accept is worse than
            // one extra attempt.
            Assert.False(PushRejection.IsTerminal("sale_void", "NON_POSITIVE_QTY:9f2c-11"));
            Assert.False(PushRejection.IsTerminal("sale", "PRODUCT_NOT_FOUND"));
            Assert.False(PushRejection.IsTerminal("sale", "NON_POSITIVE_QTY_EXTRA:x"));
            Assert.False(PushRejection.IsTerminal("sale", null));
        }

        [Fact]
        public void The_Sale_Refusal_Names_What_To_Do_And_Never_Shows_The_Detail()
        {
            var reasons = new[]
            {
                "NON_POSITIVE_QTY:9f2c-11",
                "MISSING_CLIENT_PRICE:ghost",
                "NEGATIVE_CLIENT_PRICE:ghost",
                "NON_FINITE_QTY:9f2c-11",
                "NON_FINITE_PRICE:ghost",
            };
            foreach (var reason in reasons)
            {
                var text = PushRejection.Arabic("sale", reason);
                Assert.Matches("[\u0621-\u064A]", text);
                // The detail is a product id for a quantity refusal. An identifier in an
                // Arabic sentence is noise, so it is a lookup key and never rendered; the
                // panel row names the line from the local record instead.
                Assert.DoesNotContain("9f2c-11", text);
                Assert.DoesNotContain("ghost", text);
                Assert.DoesNotContain(PushRejection.CodeOf(reason), text);
                Assert.Contains("أعد إدخال الفاتورة", text);
                // A sale the server refused has no return on it. Telling the owner to
                // cancel a return would send him looking for one that does not exist.
                Assert.DoesNotContain("سجل المرتجعات", text);
            }
            // 1080 (M2): the non-finite sentences are their own, and each says only its
            // own half. "The quantity is zero or less" is false for NaN, so reusing that
            // sentence would tell the cashier something that is not true.
            var nanQty = PushRejection.Arabic("sale", "NON_FINITE_QTY:9f2c-11");
            var nanPrice = PushRejection.Arabic("sale", "NON_FINITE_PRICE:ghost");
            Assert.Contains("كمية", nanQty);
            Assert.DoesNotContain("سعر", nanQty);
            Assert.Contains("سعر", nanPrice);
            Assert.DoesNotContain("كمية", nanPrice);
            Assert.DoesNotContain("صفر أو أقل", nanQty);
            Assert.NotEqual(nanQty, nanPrice);
            Assert.True(PushRejection.IsTerminal("sale", "NON_FINITE_QTY:9f2c-11"));
            Assert.True(PushRejection.IsTerminal("sale", "NON_FINITE_PRICE:ghost"));
            Assert.Equal("9f2c-11", PushRejection.DetailOf("NON_POSITIVE_QTY:9f2c-11"));
            Assert.Equal("ghost", PushRejection.DetailOf("MISSING_CLIENT_PRICE:ghost"));
            Assert.Null(PushRejection.DetailOf("NON_POSITIVE_QTY"));
            Assert.Null(PushRejection.DetailOf("NON_POSITIVE_QTY:"));
            Assert.Null(PushRejection.DetailOf(null));
        }

        [Fact]
        public void A_Refused_Sale_Leaves_The_Queue_And_The_Queue_Moves_Past_It()
        {
            using (var store = new OutboxStore(_path))
            {
                var keep = OutboxPayloads.BulkPricePct(10);
                var refused = SaleOp();
                store.Enqueue(keep);
                store.Enqueue(refused);
                Assert.Equal(2, store.PendingCount());

                store.MarkRejected(refused.OpId, "NON_POSITIVE_QTY:9f2c-11", DateTimeOffset.UtcNow);

                Assert.Equal(1, store.PendingCount());          // not waiting to upload any more
                Assert.Equal(1, store.RejectedCount());
                Assert.Equal("sale", store.Rejected(10)[0].Type);
                Assert.DoesNotContain(store.Pending(50), o => o.OpId == refused.OpId);
                Assert.Contains(store.Pending(50), o => o.OpId == keep.OpId);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Refused_Sale_Is_Not_Sent_Again_On_The_Next_Flush()
        {
            // The whole point of the classification: without it this sale is pushed on
            // every flush forever, the cashier is told nothing, and the sale is on neither
            // the server nor the screen.
            var op = SaleOp();
            var answer = "{\"ok\":true,\"results\":[{\"op_id\":\"" + op.OpId +
                         "\",\"ok\":false,\"reason\":\"NON_POSITIVE_QTY:9f2c-11\"}]}";
            var stub = new StubHandler().Ok(answer);
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(op);
                var engine = new SyncEngine(store, client, "m-1");

                var first = await engine.FlushAsync();
                Assert.Single(first.Rejected);
                Assert.Equal("NON_POSITIVE_QTY:9f2c-11", first.Rejected[0].Reason);
                Assert.Equal("sale", first.Rejected[0].Type);
                Assert.Equal(0, first.Failed);                  // not a failure of this flush
                Assert.Equal(0, store.PendingCount());
                Assert.Equal(1, store.RejectedCount());

                var second = await engine.FlushAsync();
                Assert.Equal(1, stub.Requests.Count);            // never sent a second time
                Assert.Empty(second.Rejected);
            }
        }

        /// <summary>
        /// A sale payload only as far as the queue is concerned: this file tests the answer
        /// the server gives, not the sale. shift_id carries a server shift id, which the
        /// engine passes through untouched (no shift_open is queued behind it here).
        /// </summary>
        private static OutboxOp SaleOp()
        {
            return new OutboxOp("sale",
                "{\"items\":[{\"product_id\":\"p-1\",\"name\":\"widget\",\"qty\":-1,\"unit_price\":100}]," +
                "\"total\":100,\"payments\":[{\"method\":\"cash\",\"amount\":100}]," +
                "\"shift_id\":\"srv-shift-1\"}");
        }

        [Fact]
        public void A_Catalog_Price_Refusal_Names_The_Owner_Who_Can_Fix_It()
        {
            var reason = "CATALOG_PRICE_UNUSABLE:كونتافيفير";
            var text = PushRejection.Arabic("sale", reason);
            // The sentence must not tell the cashier to correct and re-enter: the price is the
            // shop's catalog, not his line, and he has no way to change it.
            Assert.DoesNotContain("أعد إدخال", text);
            Assert.Contains("المخزن", text);
            Assert.Contains("الطابور", text);
            Assert.Equal("كونتافيفير", PushRejection.DetailOf(reason));
        }
    }
}
