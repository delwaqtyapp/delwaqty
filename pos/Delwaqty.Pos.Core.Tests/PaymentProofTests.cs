using System;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The transfer reference and the customer's picture follow the sale (670): queued
    /// locally with it, uploaded on a later pass, retried until the server takes them,
    /// and never able to hold a sale back. No test here touches the network.
    /// </summary>
    public class PaymentProofTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "proof-" + Guid.NewGuid());
        public PaymentProofTests() { Directory.CreateDirectory(_dir); }
        public void Dispose() { try { Directory.Delete(_dir, true); } catch { } }

        private string DbPath { get { return Path.Combine(_dir, "till.db"); } }

        [Fact]
        public void A_Reference_Is_Queued_And_Marked_Done()
        {
            using (var store = new OutboxStore(DbPath))
            {
                store.PaymentMeta.Save("op-1", 0, "instapay", 120m, " 123456789012 ", null);
                var pending = store.PaymentMeta.Pending(10);
                Assert.Single(pending);
                Assert.Equal("123456789012", pending[0].TransferRef);
                Assert.Equal(120m, pending[0].Amount);

                store.PaymentMeta.MarkDone("op-1", 0, "m-1/op-1/proof-0.jpg");
                Assert.Empty(store.PaymentMeta.Pending(10));
            }
        }

        [Fact]
        public void Two_Alike_Payments_On_One_Sale_Stay_Two_Rows()
        {
            using (var store = new OutboxStore(DbPath))
            {
                store.PaymentMeta.Save("op-8", 0, "instapay", 50m, "111111111111", null);
                store.PaymentMeta.Save("op-8", 1, "instapay", 50m, "222222222222", null);
                var pending = store.PaymentMeta.Pending(10);
                Assert.Equal(2, pending.Count);
                Assert.Equal("111111111111", pending[0].TransferRef);
                Assert.Equal("222222222222", pending[1].TransferRef);

                store.PaymentMeta.MarkDone("op-8", 1, null);
                var left = store.PaymentMeta.Pending(10);
                Assert.Single(left);
                Assert.Equal(0, left[0].Index);
            }
        }

        [Fact]
        public void Nothing_Recorded_Means_Nothing_Queued()
        {
            using (var store = new OutboxStore(DbPath))
            {
                store.PaymentMeta.Save("op-2", 0, "cash", 50m, null, null);
                Assert.Empty(store.PaymentMeta.Pending(10));
            }
        }

        [Fact]
        public async Task The_Picture_Uploads_Then_The_Reference_Is_Recorded()
        {
            var file = Path.Combine(_dir, "transfer.jpg");
            File.WriteAllBytes(file, new byte[] { 1, 2, 3, 4 });

            var stub = new StubHandler().Ok("{}").Ok("{\"ok\":true}");
            var rpc = new SyncClient("https://proj.supabase.co", "anon", new HttpClient(stub));
            rpc.DeviceId = "d-1";
            rpc.DeviceSecret = "s-1";

            using (var store = new OutboxStore(DbPath))
            {
                store.PaymentMeta.Save("op-3", 1, "instapay", 75m, "998877665544", file);

                var accepted = await PaymentProofSync.FlushAsync(rpc, store.PaymentMeta, "m-1");

                Assert.Equal(1, accepted);
                Assert.Empty(store.PaymentMeta.Pending(10));
                Assert.False(File.Exists(file));           // the local copy goes once it landed
                Assert.Equal(2, stub.Requests.Count);
                Assert.Contains("/storage/v1/object/cashier-payment-proofs/m-1/op-3/proof-1.jpg",
                                stub.Requests[0].Url);
                Assert.Contains("cashier_payment_proof_set", stub.Requests[1].Url);
                Assert.Contains("998877665544", stub.Requests[1].Body);
                Assert.Contains("p_device_id", stub.Requests[1].Body);
                Assert.Contains("\"p_payment_index\":1", stub.Requests[1].Body);
                Assert.Contains("m-1/op-3/proof-1.jpg", stub.Requests[1].Body);
                Assert.Contains("d-1", stub.Requests[1].Body);
            }
        }

        [Fact]
        public async Task A_Refused_Upload_Keeps_The_Row_And_Never_Calls_The_Rpc()
        {
            var file = Path.Combine(_dir, "transfer2.jpg");
            File.WriteAllBytes(file, new byte[] { 5, 6 });

            var stub = new StubHandler().Respond(HttpStatusCode.Forbidden, "{}");
            var rpc = new SyncClient("https://proj.supabase.co", "anon", new HttpClient(stub));
            rpc.DeviceId = "d-1";
            rpc.DeviceSecret = "s-1";

            using (var store = new OutboxStore(DbPath))
            {
                store.PaymentMeta.Save("op-4", 0, "vodafone_cash", 30m, "1234567", file);

                var accepted = await PaymentProofSync.FlushAsync(rpc, store.PaymentMeta, "m-1");

                Assert.Equal(0, accepted);
                Assert.Single(store.PaymentMeta.Pending(10));
                Assert.True(File.Exists(file));
                Assert.Single(stub.Requests);              // upload only
            }
        }

        [Fact]
        public async Task A_Refused_Rpc_Keeps_The_Row_For_The_Next_Pass()
        {
            var stub = new StubHandler().Ok("{\"ok\":false,\"error\":\"sale_not_found\"}");
            var rpc = new SyncClient("https://proj.supabase.co", "anon", new HttpClient(stub));
            rpc.DeviceId = "d-1";
            rpc.DeviceSecret = "s-1";

            using (var store = new OutboxStore(DbPath))
            {
                store.PaymentMeta.Save("op-5", 0, "instapay", 20m, "555666777888", null);

                Assert.Equal(0, await PaymentProofSync.FlushAsync(rpc, store.PaymentMeta, "m-1"));
                Assert.Single(store.PaymentMeta.Pending(10));
            }
        }

        [Fact]
        public async Task An_Upload_That_Landed_Is_Not_Repeated_When_The_Call_Fails()
        {
            var file = Path.Combine(_dir, "transfer3.jpg");
            File.WriteAllBytes(file, new byte[] { 9, 9 });

            // upload ok, call refused, then the call succeeds on the next pass
            var stub = new StubHandler().Ok("{}").Ok("{\"ok\":false}").Ok("{\"ok\":true}");
            var rpc = new SyncClient("https://proj.supabase.co", "anon", new HttpClient(stub));
            rpc.DeviceId = "d-1";
            rpc.DeviceSecret = "s-1";

            using (var store = new OutboxStore(DbPath))
            {
                store.PaymentMeta.Save("op-6", 0, "instapay", 15m, "111222333444", file);

                Assert.Equal(0, await PaymentProofSync.FlushAsync(rpc, store.PaymentMeta, "m-1"));
                Assert.Single(store.PaymentMeta.Pending(10));
                Assert.Equal(2, stub.Requests.Count);      // upload + refused call

                Assert.Equal(1, await PaymentProofSync.FlushAsync(rpc, store.PaymentMeta, "m-1"));
                Assert.Equal(3, stub.Requests.Count);      // only the call, no second upload
                Assert.Contains("cashier_payment_proof_set", stub.Requests[2].Url);
                Assert.Empty(store.PaymentMeta.Pending(10));
            }
        }

        [Theory]
        [InlineData(409, "{}", true)]
        [InlineData(400, "{\"statusCode\":\"409\",\"error\":\"Duplicate\"}", true)]
        [InlineData(400, "{\"statusCode\":409}", true)]
        [InlineData(400, "{\"statusCode\":\"400\",\"error\":\"Bad\"}", false)]
        [InlineData(403, "{}", false)]
        public async Task A_Duplicate_Upload_Counts_As_Uploaded(int status, string body, bool expected)
        {
            var stub = new StubHandler().Respond((HttpStatusCode)status, body);
            var rpc = new SyncClient("https://proj.supabase.co", "anon", new HttpClient(stub));
            Assert.Equal(expected, await rpc.StorageUploadAsync("cashier-payment-proofs", "m/op/p.jpg", new byte[] { 1 }, "image/jpeg"));
        }

        [Fact]
        public async Task A_Vanished_Picture_With_No_Reference_Is_Given_Up_Not_Retried_For_Ever()
        {
            var stub = new StubHandler().Ok("{\"ok\":true}");
            var rpc = new SyncClient("https://proj.supabase.co", "anon", new HttpClient(stub));
            rpc.DeviceId = "d-1";
            rpc.DeviceSecret = "s-1";
            using (var store = new OutboxStore(DbPath))
            {
                store.PaymentMeta.Save("op-9", 0, "instapay", 15m, null, Path.Combine(_dir, "gone.jpg"));
                Assert.Equal(0, await PaymentProofSync.FlushAsync(rpc, store.PaymentMeta, "m-1"));
                Assert.Empty(store.PaymentMeta.Pending(10));
                Assert.Equal(1, store.PaymentMeta.FailedCount());
                Assert.Equal(1, store.PaymentMeta.UnuploadedProofCount());
                Assert.Empty(stub.Requests);
            }
        }

        [Fact]
        public async Task A_Vanished_Picture_Does_Not_Hold_Back_The_Reference()
        {
            var stub = new StubHandler().Ok("{\"ok\":true}");
            var rpc = new SyncClient("https://proj.supabase.co", "anon", new HttpClient(stub));
            rpc.DeviceId = "d-1";
            rpc.DeviceSecret = "s-1";
            using (var store = new OutboxStore(DbPath))
            {
                store.PaymentMeta.Save("op-10", 0, "instapay", 15m, "121212121212", Path.Combine(_dir, "gone2.jpg"));
                Assert.Equal(1, await PaymentProofSync.FlushAsync(rpc, store.PaymentMeta, "m-1"));
                Assert.Single(stub.Requests);
                Assert.Contains("121212121212", stub.Requests[0].Body);
                Assert.DoesNotContain("p_proof_path", stub.Requests[0].Body);
                Assert.Equal(1, store.PaymentMeta.UnuploadedProofCount());   // the cashier is told the picture is missing
            }
        }

        [Fact]
        public async Task Proof_Is_Optional_And_The_Notice_Counts_Only_Failed_Attempts_Until_Acknowledged()
        {
            var stub = new StubHandler().Ok("{\"ok\":true}");
            var rpc = new SyncClient("https://proj.supabase.co", "anon", new HttpClient(stub));
            rpc.DeviceId = "d-1";
            rpc.DeviceSecret = "s-1";
            using (var store = new OutboxStore(DbPath))
            {
                // A transfer sale with no reference and no picture leaves no row at all.
                store.PaymentMeta.Save("op-11", 0, "instapay", 40m, null, null);
                Assert.Empty(store.PaymentMeta.Pending(10));
                Assert.Equal(0, store.PaymentMeta.UnuploadedProofCount());

                // A picture that vanished is a failed attempt: counted until acknowledged.
                store.PaymentMeta.Save("op-12", 0, "instapay", 15m, "343434343434", Path.Combine(_dir, "gone3.jpg"));
                Assert.Equal(1, await PaymentProofSync.FlushAsync(rpc, store.PaymentMeta, "m-1"));
                Assert.Equal(1, store.PaymentMeta.UnuploadedProofCount());
                store.PaymentMeta.AcknowledgeProofFailures();
                Assert.Equal(0, store.PaymentMeta.UnuploadedProofCount());
            }
        }

        [Fact]
        public void The_Picture_Is_Checked_When_It_Is_Picked()
        {
            var ok = Path.Combine(_dir, "ok.png");
            File.WriteAllBytes(ok, new byte[] { 1, 2, 3 });
            Assert.Null(PaymentProofSync.CheckFile(ok));

            var big = Path.Combine(_dir, "big.jpg");
            File.WriteAllBytes(big, new byte[PaymentProofSync.MaxBytes + 1]);
            Assert.NotNull(PaymentProofSync.CheckFile(big));

            var pdf = Path.Combine(_dir, "x.pdf");
            File.WriteAllBytes(pdf, new byte[] { 1 });
            Assert.NotNull(PaymentProofSync.CheckFile(pdf));
            Assert.NotNull(PaymentProofSync.CheckFile(Path.Combine(_dir, "nope.jpg")));
        }

        [Fact]
        public async Task Nothing_Is_Sent_Before_The_Till_Has_Its_Device()
        {
            var stub = new StubHandler().Ok("{\"ok\":true}");
            var rpc = new SyncClient("https://proj.supabase.co", "anon", new HttpClient(stub));

            using (var store = new OutboxStore(DbPath))
            {
                store.PaymentMeta.Save("op-7", 0, "instapay", 15m, "111222333444", null);
                Assert.Equal(0, await PaymentProofSync.FlushAsync(rpc, store.PaymentMeta, "m-1"));
                Assert.Empty(stub.Requests);
                Assert.Single(store.PaymentMeta.Pending(10));
            }
        }

        [Fact]
        public void The_Reference_Belongs_To_The_Two_Transfer_Methods_Only()
        {
            var sale = new SaleBuilder();
            sale.AddPayment("cash", 10m);
            Assert.NotNull(sale.AttachTransfer("cash", "123456789012", null));

            sale.AddPayment("instapay", 40m);
            Assert.NotNull(sale.AttachTransfer("instapay", "12345", null));      // too short
            Assert.Null(sale.AttachTransfer("instapay", "123456789012", null));
            Assert.Equal("123456789012", sale.Payments.Last().TransferRef);
            Assert.Null(sale.AttachTransfer("instapay", null, "/tmp/proof.jpg"));
            Assert.Equal("/tmp/proof.jpg", sale.Payments.Last().ProofFile);
        }

        [Fact]
        public void TryGet_Returns_The_Saved_Row_Or_Null()
        {
            using (var store = new OutboxStore(DbPath))
            {
                Assert.Null(store.PaymentMeta.TryGet("op-x", 0));
                store.PaymentMeta.Save("op-x", 1, "vodafone_cash", 40m, "1234567", null);
                var row = store.PaymentMeta.TryGet("op-x", 1);
                Assert.NotNull(row);
                Assert.Equal("1234567", row.TransferRef);
                Assert.Equal(40m, row.Amount);
                Assert.Null(store.PaymentMeta.TryGet("op-x", 0));
                Assert.Null(store.PaymentMeta.TryGet("op-y", 1));
            }
        }

        [Fact]
        public async Task A_PostSale_Proof_Flushes_Like_A_SaleTime_One()
        {
            // The cashier attaches the proof after the sale closed: the same
            // queue, the same upload, the same RPC — the sale is already on
            // the server, so the call lands on the first pass.
            var file = Path.Combine(_dir, "late.jpg");
            File.WriteAllBytes(file, new byte[] { 9, 9 });

            var stub = new StubHandler().Ok("{}").Ok("{\"ok\":true}");
            var rpc = new SyncClient("https://proj.supabase.co", "anon", new HttpClient(stub));
            rpc.DeviceId = "d-1";
            rpc.DeviceSecret = "s-1";

            using (var store = new OutboxStore(DbPath))
            {
                store.PaymentMeta.Save("op-late", 0, "instapay", 60m, null, file);

                var accepted = await PaymentProofSync.FlushAsync(rpc, store.PaymentMeta, "m-1");

                Assert.Equal(1, accepted);
                Assert.Empty(store.PaymentMeta.Pending(10));
                Assert.Contains("m-1/op-late/proof-0.jpg", stub.Requests[1].Body);
                Assert.Contains("\"p_payment_index\":0", stub.Requests[1].Body);
            }
        }
    }
}
