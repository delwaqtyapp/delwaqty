using System;
using System.IO;
using System.Net.Http;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    public class SyncEngineLocalRpcTests : IDisposable
    {
        private static SaleBuilder Sale_OneLine(decimal price)
        {
            var b = new SaleBuilder { ShiftId = "shift-1" };
            b.AddLine(new SaleLine { Name = "صنف", Qty = 1, UnitPrice = price });
            b.AddPayment("cash", price);
            b.Close();
            return b;
        }

        // The sale-state read a requeued void makes before it is sent. "Completed, nothing
        // returned" is the ordinary case: the reversal is still the right thing to send.
        private const string VoidReadable = "{\"ok\":true,\"status\":\"completed\",\"returned_total\":0}";

        private readonly string _path = Path.Combine(Path.GetTempPath(), "outbox-" + Guid.NewGuid() + ".db");
        public void Dispose() { Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); if (File.Exists(_path)) File.Delete(_path); }

        [Fact]
        public async System.Threading.Tasks.Task DailyClose_Goes_To_Its_Own_Rpc_Not_SyncPush()
        {
            var stub = new StubHandler().Ok("{\"ok\":true,\"expected_cash\":500}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(OutboxPayloads.DailyClose("shift-1", 500m));
                var engine = new SyncEngine(store, client, "m-1");
                var res = await engine.FlushAsync();
                Assert.Equal(1, res.Synced);
                Assert.Equal(0, res.Failed);
                Assert.Contains("cashier_daily_close", stub.Requests[0].Url);
                Assert.Contains("shift-1", stub.Requests[0].Body);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task DailyClose_Carries_The_Opening_Float_Only_When_Given()
        {
            var stub = new StubHandler().Ok("{\"ok\":true}").Ok("{\"ok\":true}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(OutboxPayloads.DailyClose("shift-1", 500m, 300m));
                store.Enqueue(OutboxPayloads.DailyClose("shift-2", 100m));
                var res = await new SyncEngine(store, client, "m-1").FlushAsync();
                Assert.Equal(2, res.Synced);
                Assert.Contains("\"p_opening_float\":300", stub.Requests[0].Body);
                Assert.DoesNotContain("p_opening_float", stub.Requests[1].Body);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Resend_Sends_Only_The_Op_That_Was_Pressed()
        {
            var refused = OutboxPayloads.SaleVoid("sale-1", "سبب");
            var other = OutboxPayloads.BulkPricePct(10);
            var answer = "{\"ok\":true,\"results\":[{\"op_id\":\"" + refused.OpId + "\",\"ok\":true}]}";
            var stub = new StubHandler().Route("cashier_sale_returnable", VoidReadable).Ok(answer);
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(refused);
                store.Enqueue(other);
                store.MarkRejected(refused.OpId, "NON_POSITIVE_QTY:9f2c-11", DateTimeOffset.UtcNow);
                var engine = new SyncEngine(store, client, "m-1");

                var res = await engine.ResendOneAsync(refused.OpId);

                Assert.Equal(1, res.Synced);
                Assert.Equal(0, res.Failed);
                Assert.Single(stub.Pushes);                         // one push, not a flush
                Assert.Contains(refused.OpId, stub.Pushes[0].Body);
                Assert.DoesNotContain(other.OpId, stub.Pushes[0].Body);
                Assert.Equal(1, store.PendingCount());              // the other op was not swept along
                Assert.Equal(0, store.RejectedCount());
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Double_Resend_Sends_The_Same_Op_Id_And_Books_Once()
        {
            // The whole safety argument in one test: a resend must reach the server under the
            // SAME op id, because that is the idempotency key. The server's half - that the
            // second answer is already-booked and writes no second sale, payment, stock move or
            // commission - is proven in the SQL proof, case H, on counts. This is the till's
            // half: same id on the wire, and the op leaves the queue once.
            // A void, not a sale, and only because the sale refusal codes (NON_POSITIVE_QTY and
            // the rest) live on the 1069 branch, not on this one: on this branch a sale answer is
            // never terminal, so it would stay queued and never reach a resend. The transport
            // claim below is the same for any op; the sale's own counts are proven server-side in
            // the SQL proof, case H. When 1069 lands, switch this op to a sale and the assertions
            // stay identical.
            var sale = OutboxPayloads.SaleVoid("sale-1", "سبب");
            var refusedAnswer = "{\"ok\":true,\"results\":[{\"op_id\":\"" + sale.OpId +
                                "\",\"ok\":false,\"reason\":\"" + PushRejection.SaleHasReturns + "\"}]}";
            var bookedAnswer = "{\"ok\":true,\"results\":[{\"op_id\":\"" + sale.OpId +
                               "\",\"ok\":true,\"duplicate\":true,\"sale_id\":\"srv-sale-1\"}]}";
            var stub = new StubHandler().Route("cashier_sale_returnable", VoidReadable).Ok(refusedAnswer).Ok(bookedAnswer);
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(sale);
                var engine = new SyncEngine(store, client, "m-1");

                var first = await engine.FlushAsync();
                Assert.Equal(1, first.Rejected.Count);
                Assert.Equal(1, store.RejectedCount());

                var resend = await engine.ResendOneAsync(sale.OpId);
                Assert.Equal(1, resend.Synced);
                Assert.Equal(0, store.PendingCount());
                Assert.Equal(0, store.RejectedCount());

                // Both pushes carried the same op id: the server saw one operation, twice.
                Assert.Equal(2, stub.Pushes.Count);
                Assert.Contains(sale.OpId, stub.Pushes[0].Body);
                Assert.Contains(sale.OpId, stub.Pushes[1].Body);

                // And a second press has nothing to send: the op is synced, not refused again.
                var again = await engine.ResendOneAsync(sale.OpId);
                Assert.Equal(PushRejection.NotRetryable, again.Error);
                Assert.Equal(2, stub.Pushes.Count);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Resend_Never_Publishes_The_Op_As_Pending_While_It_Is_On_The_Wire()
        {
            // Clearing the refusal before the send put the op back in the queue, and a flush
            // running at that moment could pick it up too - two pushes for one press. The op is
            // sent from where it is instead, so during the send it is still refused and still
            // out of the flush's reach. This asserts the state the old code published.
            var void_ = OutboxPayloads.SaleVoid("sale-1", "سبب");
            var refusedAnswer = "{\"ok\":true,\"results\":[{\"op_id\":\"" + void_.OpId +
                                "\",\"ok\":false,\"reason\":\"" + PushRejection.SaleHasReturns + "\"}]}";
            var bookedAnswer = "{\"ok\":true,\"results\":[{\"op_id\":\"" + void_.OpId +
                               "\",\"ok\":true,\"duplicate\":true,\"sale_id\":\"srv-1\"}]}";
            var stub = new StubHandler().Route("cashier_sale_returnable", VoidReadable).Ok(refusedAnswer).Ok(bookedAnswer);
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(void_);
                var engine = new SyncEngine(store, client, "m-1");
                await engine.FlushAsync();

                int pendingDuringSend = -1, rejectedDuringSend = -1;
                stub.OnSend = () =>
                {
                    if (stub.Pushes.Count != 2) return;     // the resend, not the first push
                    pendingDuringSend = store.PendingCount();
                    rejectedDuringSend = store.RejectedCount();
                };

                var res = await engine.ResendOneAsync(void_.OpId);

                Assert.Equal(1, res.Synced);
                Assert.Equal(0, pendingDuringSend);      // never queued behind the send
                Assert.Equal(1, rejectedDuringSend);     // still a refusal while it is on the wire
                Assert.Equal(0, store.PendingCount());
                Assert.Equal(0, store.RejectedCount());
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Resend_Rewrites_A_Local_Shift_Id_Like_An_Ordinary_Send()
        {
            // The resend used to go straight to the wire, skipping the remapping the flush
            // does, so a sale still carrying its LOCAL shift id reached the server and died on
            // its ::uuid cast - an error that is not a refusal code, so it retried forever.
            var sale = OutboxPayloads.SaleVoid("sale-1", "سبب");
            var withLocalShift = System.Text.Json.JsonSerializer.Serialize(new
            {
                sale_op_id = "sale-1",
                reason = "سبب",
                shift_id = "local-shift-1",
            });
            var refusedAnswer = "{\"ok\":true,\"results\":[{\"op_id\":\"" + sale.OpId +
                                "\",\"ok\":false,\"reason\":\"" + PushRejection.SaleHasReturns + "\"}]}";
            var okAnswer = "{\"ok\":true,\"results\":[{\"op_id\":\"" + sale.OpId +
                           "\",\"ok\":true}]}";
            var stub = new StubHandler().Route("cashier_sale_returnable", VoidReadable).Ok(refusedAnswer).Ok(okAnswer);
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                var op = new OutboxOp("sale_void", withLocalShift);
                op.OpId = sale.OpId;
                store.Enqueue(op);
                var engine = new SyncEngine(store, client, "m-1");
                await engine.FlushAsync();
                Assert.Equal(1, store.RejectedCount());

                store.SetServerId("shift", "local-shift-1", "srv-shift-1");
                var res = await engine.ResendOneAsync(sale.OpId);

                Assert.Equal(1, res.Synced);
                Assert.Equal(2, stub.Pushes.Count);
                Assert.Contains("srv-shift-1", stub.Pushes[1].Body);
                Assert.DoesNotContain("local-shift-1", stub.Pushes[1].Body);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Replayed_Sale_Is_Booked_With_Its_Figures_Unconfirmed()
        {
            // A duplicate answer carries the sale id and nothing else. A replay happens
            // exactly when the first answer was lost, so the till never saw the server's
            // total, its repricing or its commission flag. The sale is on the server - it is
            // not a failure - but the till cannot claim the two agree, and it says so on the
            // sale instead of assuming it.
            var built = Sale_OneLine(100m);
            var sale = OutboxPayloads.Sale(built);
            var dupAnswer = "{\"ok\":true,\"results\":[{\"op_id\":\"" + sale.OpId +
                            "\",\"ok\":true,\"duplicate\":true,\"sale_id\":\"srv-1\"}]}";
            var stub = new StubHandler().Ok(dupAnswer);
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var db = new PosLocalDb(_path, importLegacy: false))
            {
                db.Sales.Add(new LocalSalesLog.OutboxOpRef(sale.OpId), built, "shift-1");
                db.Outbox.Enqueue(sale);
                var engine = new SyncEngine(db.Outbox, client, "m-1", db.Sales);

                var res = await engine.FlushAsync();

                Assert.Equal(1, res.Synced);                       // booked, not failed
                var row = db.Sales.Get(sale.OpId);
                Assert.NotNull(row);
                Assert.True(row.FiguresUnconfirmed);
                Assert.Equal("completed", row.Status);             // not an error state
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Later_Replay_That_Carries_The_Figures_Clears_The_Marker()
        {
            // The marker must not outlive the answer it was waiting for. A server that
            // learns to carry the figures on a duplicate must be able to replace "unknown"
            // with the real ones - otherwise the till shows a warning forever.
            var built = Sale_OneLine(100m);
            var sale = OutboxPayloads.Sale(built);
            var withoutFigures = "{\"ok\":true,\"results\":[{\"op_id\":\"" + sale.OpId +
                                 "\",\"ok\":true,\"duplicate\":true,\"sale_id\":\"srv-1\"}]}";
            var withFigures = "{\"ok\":true,\"results\":[{\"op_id\":\"" + sale.OpId +
                              "\",\"ok\":true,\"duplicate\":true,\"sale_id\":\"srv-1\",\"total\":100}]}";
            var stub = new StubHandler().Ok(withoutFigures).Ok(withFigures);
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var db = new PosLocalDb(_path, importLegacy: false))
            {
                db.Sales.Add(new LocalSalesLog.OutboxOpRef(sale.OpId), built, "shift-1");
                db.Outbox.Enqueue(sale);
                var engine = new SyncEngine(db.Outbox, client, "m-1", db.Sales);
                await engine.FlushAsync();
                Assert.True(db.Sales.Get(sale.OpId).FiguresUnconfirmed);

                // The same op comes back around with the figures this time.
                db.Outbox.MarkUnsynced(sale.OpId);
                await engine.FlushAsync();

                Assert.False(db.Sales.Get(sale.OpId).FiguresUnconfirmed);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Resend_Of_A_Void_For_A_Sale_Already_Voided_Sends_Nothing()
        {
            // The server keys a void by SALE, not by op id: a second void of an already voided
            // sale answers "replayed, ok" and writes nothing. So a resend here is not a second
            // cancellation, and the op is RETIRED rather than refused - a refusal the till
            // cannot clear would count toward the close gate over a cancellation already done.
            var void_ = OutboxPayloads.SaleVoid("sale-1", "سبب");
            var stub = new StubHandler()
                .Route("cashier_sale_returnable", "{\"ok\":true,\"status\":\"voided\",\"returned_total\":1}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(void_);
                store.MarkRejected(void_.OpId, PushRejection.SaleHasReturns, DateTimeOffset.UtcNow);
                var engine = new SyncEngine(store, client, "m-1");

                var res = await engine.ResendOneAsync(void_.OpId);

                Assert.Equal(1, res.Synced);                      // the reversal is in place
                Assert.Null(res.Error);
                Assert.Empty(stub.Pushes);                        // nothing went to the server
                Assert.Equal(0, store.RejectedCount());           // and it is not left refused
                Assert.Equal(0, store.PendingCount());
                Assert.Contains("sale-1", stub.Requests[0].Body); // and it asked about THIS sale
                Assert.Contains("m-1", stub.Requests[0].Body);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Resend_Of_A_Void_For_A_Sale_With_Returns_Is_Refused_Without_A_Round_Trip()
        {
            // A void cannot stand over money already handed back. The read answers that before
            // the push, so the cashier gets the same refusal the server would have given, one
            // round trip earlier and without the op leaving the queue.
            var void_ = OutboxPayloads.SaleVoid("sale-1", "سبب");
            var stub = new StubHandler()
                .Route("cashier_sale_returnable", "{\"ok\":true,\"status\":\"completed\",\"returned_total\":40}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(void_);
                store.MarkRejected(void_.OpId, PushRejection.SaleHasReturns, DateTimeOffset.UtcNow);
                var engine = new SyncEngine(store, client, "m-1");

                var res = await engine.ResendOneAsync(void_.OpId);

                Assert.Equal(PushRejection.SaleHasReturns, res.Error);
                Assert.Equal(0, res.Synced);
                Assert.Empty(stub.Pushes);
                Assert.Equal(1, store.RejectedCount());
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Resend_Of_A_Void_For_A_Sale_The_Server_Never_Got_Is_Not_Dressed_Up_As_A_Retry()
        {
            // SALE_NOT_FOUND is an answer, not a failure to answer. Retrying cannot make the
            // sale exist, so it must not come back as "could not check, try again" - that
            // would send the cashier round the same loop until he gave up on the till.
            var void_ = OutboxPayloads.SaleVoid("sale-1", "سبب");
            var stub = new StubHandler()
                .Route("cashier_sale_returnable", "{\"ok\":false,\"code\":\"SALE_NOT_FOUND\"}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(void_);
                store.MarkRejected(void_.OpId, PushRejection.SaleHasReturns, DateTimeOffset.UtcNow);
                var engine = new SyncEngine(store, client, "m-1");

                var res = await engine.ResendOneAsync(void_.OpId);

                Assert.Equal(PushRejection.VoidSaleNotOnServer, res.Error);
                Assert.Equal(0, res.Synced);
                Assert.Empty(stub.Pushes);
                Assert.Equal(1, store.RejectedCount());
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Resend_Of_A_Void_Is_Not_Sent_When_The_Sale_State_Cannot_Be_Read()
        {
            // "I could not ask" is not proof that the reversal still stands. A dead read must
            // not degrade into an ordinary send, or the guard disappears exactly when the
            // connection is bad - which is when a requeue happens.
            var void_ = OutboxPayloads.SaleVoid("sale-1", "سبب");
            var stub = new StubHandler().Respond(System.Net.HttpStatusCode.InternalServerError, "{}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(void_);
                store.MarkRejected(void_.OpId, PushRejection.SaleHasReturns, DateTimeOffset.UtcNow);
                var engine = new SyncEngine(store, client, "m-1");

                var res = await engine.ResendOneAsync(void_.OpId);

                Assert.Equal(PushRejection.VoidStateUnknown, res.Error);
                Assert.Equal(0, res.Synced);
                Assert.Empty(stub.Pushes);
                Assert.Equal(1, store.RejectedCount());
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task A_Resend_Of_An_Unconfirmed_Close_Sends_Nothing()
        {
            var close = OutboxPayloads.DailyClose("shift-1", 500m);
            var stub = new StubHandler();
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(close);
                store.MarkUnconfirmed(close.OpId, PushRejection.ShiftNotOpen, DateTimeOffset.UtcNow);
                var engine = new SyncEngine(store, client, "m-1");

                var res = await engine.ResendOneAsync(close.OpId);

                Assert.Equal(PushRejection.NotRetryable, res.Error);
                Assert.Empty(stub.Requests);
                Assert.Equal(0, store.PendingCount());
                Assert.Equal(1, store.RejectedCount());
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task ShiftOpen_Corrected_While_The_Push_Is_In_Flight_Is_Sent_Again()
        {
            var open = OutboxPayloads.ShiftOpen(0m);
            var answer = "{\"ok\":true,\"results\":[{\"op_id\":\"" + open.OpId +
                         "\",\"ok\":true,\"shift_id\":\"srv-1\"}]}";
            var stub = new StubHandler().Ok(answer).Ok(answer);
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(open);
                // The cashier types the real float while the first push is on the wire.
                stub.OnSend = () =>
                {
                    stub.OnSend = null;
                    store.UpdatePayload(open.OpId, OutboxPayloads.ShiftOpen(500m).PayloadJson);
                };
                var engine = new SyncEngine(store, client, "m-1");

                var first = await engine.FlushAsync();
                Assert.Contains("\"opening_float\":0", stub.Requests[0].Body);
                Assert.Equal(1, store.PendingCount());      // not frozen at the old figure
                Assert.Equal(0, first.Failed);
                Assert.True(store.IsPending(open.OpId));

                var second = await engine.FlushAsync();
                Assert.Contains("\"opening_float\":500", stub.Requests[1].Body);
                Assert.Equal(0, store.PendingCount());
                Assert.Equal(0, second.Failed);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task ShiftOpen_Left_Alone_Is_Marked_Synced_As_Before()
        {
            var open = OutboxPayloads.ShiftOpen(250m);
            var stub = new StubHandler().Ok("{\"ok\":true,\"results\":[{\"op_id\":\"" + open.OpId +
                                           "\",\"ok\":true,\"shift_id\":\"srv-1\"}]}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(open);
                await new SyncEngine(store, client, "m-1").FlushAsync();
                Assert.Equal(0, store.PendingCount());
            }
        }

        // A close refused for a reason this till does not know is not evidence that a
        // retry cannot work, so it stays queued. SHIFT_NOT_OPEN is the one reason that is
        // known to be final, and it has its own test in CloseRefusalTests: it leaves the
        // queue with the reason recorded instead of retrying forever.
        [Fact]
        public async System.Threading.Tasks.Task DailyClose_Server_Refusal_With_Unknown_Reason_Stays_Pending()
        {
            var stub = new StubHandler().Ok("{\"ok\":false,\"reason\":\"SHIFT_BUSY\"}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                var op = OutboxPayloads.DailyClose("shift-x", 100m);
                store.Enqueue(op);
                var engine = new SyncEngine(store, client, "m-1");
                var res = await engine.FlushAsync();
                Assert.Equal(0, res.Synced);
                Assert.Equal(1, res.Failed);
                Assert.Equal("SHIFT_BUSY", res.Failures[0].Reason);
                Assert.Equal(1, store.PendingCount()); // still queued for retry
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task Push_Counts_Repriced_And_ClientPriced_Lines()
        {
            var saleOpId = Guid.NewGuid().ToString();
            var stub = new StubHandler().Ok(
                "{\"ok\":true,\"results\":[{\"op_id\":\"" + saleOpId + "\",\"ok\":true," +
                "\"sale_id\":\"s-1\",\"total\":66,\"repriced\":1,\"client_priced\":1}]}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                var s = new SaleBuilder();
                s.AddLine(new SaleLine { Name = "زيت عافية", Qty = 2, UnitPrice = 33 });
                s.AddPayment("cash", 66);
                s.Close();
                var op = OutboxPayloads.Sale(s);
                store.Enqueue(new OutboxOp(op.Type, op.PayloadJson) { OpId = saleOpId });
                var engine = new SyncEngine(store, client, "m-1");
                var res = await engine.FlushAsync();
                Assert.Equal(1, res.Synced);
                Assert.Equal(1, res.RepricedLines);
                Assert.Equal(1, res.ClientPricedLines);
                Assert.Equal(0, store.PendingCount());
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task Push_Surfaces_Sales_Without_Commission()
        {
            var saleOpId = Guid.NewGuid().ToString();
            var stub = new StubHandler().Ok(
                "{\"ok\":true,\"results\":[{\"op_id\":\"" + saleOpId + "\",\"ok\":true," +
                "\"sale_id\":\"s-9\",\"total\":66,\"commission_missing\":true}]," +
                "\"commission_missing\":[\"s-9\"]}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                var s = new SaleBuilder();
                s.AddLine(new SaleLine { Name = "زيت عافية", Qty = 2, UnitPrice = 33 });
                s.AddPayment("cash", 66);
                s.Close();
                var op = OutboxPayloads.Sale(s);
                store.Enqueue(new OutboxOp(op.Type, op.PayloadJson) { OpId = saleOpId });
                var engine = new SyncEngine(store, client, "m-1");
                var res = await engine.FlushAsync();
                Assert.Equal(1, res.Synced);
                // Flagged twice in one answer (own result + top level): listed once.
                Assert.Single(res.CommissionMissingSaleIds);
                Assert.Equal("s-9", res.CommissionMissingSaleIds[0]);
                // The sale's own result also maps it to the local op id, so
                // the till can point at the invoice in the journal.
                Assert.Equal(saleOpId, res.CommissionMissingOpIds["s-9"]);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task Push_Surfaces_Server_Approved_Totals()
        {
            var saleOpId = Guid.NewGuid().ToString();
            var stub = new StubHandler().Ok(
                "{\"ok\":true,\"results\":[{\"op_id\":\"" + saleOpId + "\",\"ok\":true," +
                "\"sale_id\":\"s-2\",\"total\":60}]}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                var s = new SaleBuilder();
                s.AddLine(new SaleLine { Name = "زيت عافية", Qty = 2, UnitPrice = 33 });
                s.AddPayment("cash", 66);
                s.Close();
                var op = OutboxPayloads.Sale(s);
                store.Enqueue(new OutboxOp(op.Type, op.PayloadJson) { OpId = saleOpId });
                var engine = new SyncEngine(store, client, "m-1");
                var res = await engine.FlushAsync();
                Assert.Equal(1, res.Synced);
                Assert.Single(res.AdjustedTotals);
                Assert.Equal(saleOpId, res.AdjustedTotals[0].Key);
                Assert.Equal(60, res.AdjustedTotals[0].Value);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task Push_Surfaces_Sale_Without_Commission_Flag_Only()
        {
            // Older server answer: per-op flag, no top-level list.
            var saleOpId = Guid.NewGuid().ToString();
            var stub = new StubHandler().Ok(
                "{\"ok\":true,\"results\":[{\"op_id\":\"" + saleOpId + "\",\"ok\":true," +
                "\"sale_id\":\"s-9\",\"total\":66,\"commission_missing\":true}]}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                var s = new SaleBuilder();
                s.AddLine(new SaleLine { Name = "زيت عافية", Qty = 2, UnitPrice = 33 });
                s.AddPayment("cash", 66);
                s.Close();
                var op = OutboxPayloads.Sale(s);
                store.Enqueue(new OutboxOp(op.Type, op.PayloadJson) { OpId = saleOpId });
                var engine = new SyncEngine(store, client, "m-1");
                var res = await engine.FlushAsync();
                Assert.Equal(1, res.Synced);
                Assert.Single(res.CommissionMissingSaleIds);
                Assert.Equal("s-9", res.CommissionMissingSaleIds[0]);
                Assert.Equal(saleOpId, res.CommissionMissingOpIds["s-9"]);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task Push_Surfaces_Sale_Without_Commission_List_Only()
        {
            // Older server answer: top-level list, no per-op flag — the sale
            // surfaces, but with no local op id to map it to.
            var saleOpId = Guid.NewGuid().ToString();
            var stub = new StubHandler().Ok(
                "{\"ok\":true,\"results\":[{\"op_id\":\"" + saleOpId + "\",\"ok\":true," +
                "\"sale_id\":\"s-9\",\"total\":66}]," +
                "\"commission_missing\":[\"s-9\"]}");
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                var s = new SaleBuilder();
                s.AddLine(new SaleLine { Name = "زيت عافية", Qty = 2, UnitPrice = 33 });
                s.AddPayment("cash", 66);
                s.Close();
                var op = OutboxPayloads.Sale(s);
                store.Enqueue(new OutboxOp(op.Type, op.PayloadJson) { OpId = saleOpId });
                var engine = new SyncEngine(store, client, "m-1");
                var res = await engine.FlushAsync();
                Assert.Equal(1, res.Synced);
                Assert.Single(res.CommissionMissingSaleIds);
                Assert.Equal("s-9", res.CommissionMissingSaleIds[0]);
                Assert.Empty(res.CommissionMissingOpIds);
            }
        }

        [Fact]
        public async System.Threading.Tasks.Task Network_Failure_Keeps_Everything_Pending()
        {
            var stub = new StubHandler(); // no scripted response -> 404
            var client = new SyncClient("https://x.supabase.co", "anon", new HttpClient(stub));
            using (var store = new OutboxStore(_path))
            {
                store.Enqueue(OutboxPayloads.Customer("احمد", "010", null));
                var engine = new SyncEngine(store, client, "m-1");
                var res = await engine.FlushAsync();
                Assert.Equal(1, res.Failed);
                Assert.Equal(1, store.PendingCount());
            }
        }
    }
}
