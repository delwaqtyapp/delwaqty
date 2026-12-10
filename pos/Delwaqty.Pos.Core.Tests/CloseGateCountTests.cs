using System;
using System.IO;
using Delwaqty.Pos.Core.Sales;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// The close gate refuses on the number of refusals recorded after the last close, and that
    /// number is an order comparison, not a date. Each test here pins one side of the comparison:
    /// a refusal before the close does not count, a refusal after it does, and a row with no order
    /// value counts whenever it cannot be shown to be older than the close.
    /// </summary>
    public class CloseGateCountTests
    {
        private static string NewDbPath()
        {
            return Path.Combine(Path.GetTempPath(), "closegate-" + Guid.NewGuid().ToString("N") + ".db");
        }

        private static OutboxOp Sale()
        {
            var sale = new SaleBuilder { ShiftId = "shift-1" };
            sale.AddLine(new SaleLine { Name = "كونتافيفير", Qty = 1, UnitPrice = 25 });
            sale.AddPayment("cash", 25);
            sale.Close();
            return OutboxPayloads.Sale(sale);
        }

        private static OutboxOp Close()
        {
            return OutboxPayloads.DailyClose("shift-1", 25m);
        }

        [Fact]
        public void Refusals_Before_Any_Close_All_Count()
        {
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var a = Sale();
                    var b = Sale();
                    store.Enqueue(a);
                    store.Enqueue(b);
                    var now = DateTimeOffset.UtcNow;
                    store.MarkRejected(a.OpId, "NON_POSITIVE_QTY", now);
                    store.MarkRejected(b.OpId, "MISSING_CLIENT_PRICE", now);
                    Assert.Equal(2, store.RefusedSinceLastClose());
                    Assert.Equal(2, store.RejectedCount());
                }
            }
            finally { File.Delete(path); }
        }

        [Fact]
        public void A_Close_Clears_The_Count_And_A_Later_Refusal_Raises_It()
        {
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var before = Sale();
                    store.Enqueue(before);
                    store.MarkRejected(before.OpId, "NON_POSITIVE_QTY", DateTimeOffset.UtcNow);
                    Assert.Equal(1, store.RefusedSinceLastClose());

                    store.Enqueue(Close());
                    Assert.Equal(0, store.RefusedSinceLastClose());

                    var after = Sale();
                    store.Enqueue(after);
                    store.MarkRejected(after.OpId, "MISSING_CLIENT_PRICE", DateTimeOffset.UtcNow);
                    Assert.Equal(1, store.RefusedSinceLastClose());
                    // Both rows are still on the panel: the gate counts since the close, the
                    // panel shows every refusal. Two different questions, two different numbers.
                    Assert.Equal(2, store.RejectedCount());
                }
            }
            finally { File.Delete(path); }
        }

        [Fact]
        public void Queueing_The_Same_Close_Again_Does_Not_Move_The_Line()
        {
            // The close is enqueued with INSERT OR IGNORE, and the order value is taken only when
            // the row was really inserted. A retry of the same close must not raise the line and
            // hide the refusals recorded after the first one.
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var close = Close();
                    store.Enqueue(close);
                    var after = Sale();
                    store.Enqueue(after);
                    store.MarkRejected(after.OpId, "NON_POSITIVE_QTY", DateTimeOffset.UtcNow);
                    Assert.Equal(1, store.RefusedSinceLastClose());

                    store.Enqueue(close);
                    Assert.Equal(1, store.RefusedSinceLastClose());
                }
            }
            finally { File.Delete(path); }
        }

        [Fact]
        public void A_Refusal_With_No_Order_Value_Counts_Until_A_Close_Has_One()
        {
            // Rows written before rejected_seq existed carry NULL. They must not be mistaken for
            // refusals older than a close they predate by an unknown amount, so with no close
            // value they count; once a close carries a value above zero they are the oldest.
            var path = NewDbPath();
            try
            {
                using (var store = new OutboxStore(path))
                {
                    var legacy = Sale();
                    store.Enqueue(legacy);
                    store.MarkRejected(legacy.OpId, "NON_POSITIVE_QTY", DateTimeOffset.UtcNow);
                    using (var raw = new Microsoft.Data.Sqlite.SqliteConnection("Data Source=" + path))
                    {
                        raw.Open();
                        using (var cmd = raw.CreateCommand())
                        {
                            cmd.CommandText = "UPDATE outbox SET rejected_seq = NULL WHERE op_id = $id;";
                            cmd.Parameters.AddWithValue("$id", legacy.OpId);
                            cmd.ExecuteNonQuery();
                        }
                    }
                    Assert.Equal(1, store.RefusedSinceLastClose());

                    store.Enqueue(Close());
                    Assert.Equal(0, store.RefusedSinceLastClose());
                }
            }
            finally { File.Delete(path); }
        }
    }
}
