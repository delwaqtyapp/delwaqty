using System;
using System.IO;
using Delwaqty.Pos.Core.Close;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// Expected cash at close must count every drawer movement, not only sales:
    /// return cash leaves the drawer and debt repayments enter it. Before this,
    /// float 500 + cash sales 1000 - return 200 showed expected 1500 against a
    /// real drawer of 1300, a false cashier shortfall of 200.
    /// </summary>
    public class CashMovementsCloseTests : IDisposable
    {
        private readonly string _dir = Path.Combine(Path.GetTempPath(), "cashmov-" + Guid.NewGuid());
        public CashMovementsCloseTests() { Directory.CreateDirectory(_dir); }
        public void Dispose() { Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools(); Directory.Delete(_dir, true); }
        private string DbPath { get { return Path.Combine(_dir, "pos.db"); } }

        private static DailyCloseCalculator.SaleRecord CashSale(decimal total)
        {
            return new DailyCloseCalculator.SaleRecord
            {
                Status = "completed", TotalAmount = total,
                Payments = { ("cash", total) },
            };
        }

        [Fact]
        public void Return_Cash_Is_Subtracted_From_Expected_Cash()
        {
            var r = DailyCloseCalculator.Compute(500m, new[] { CashSale(1000m) }, 1300m,
                cashReturned: 200m, debtCashCollected: 0m);
            Assert.Equal(1300m, r.ExpectedCash);   // 500 + 1000 - 200, not 1500
            Assert.Equal(0m, r.Difference);
            Assert.True(r.ExpectedCashComplete);
        }

        [Fact]
        public void Debt_Cash_Collected_Is_Added_To_Expected_Cash()
        {
            var r = DailyCloseCalculator.Compute(500m, new[] { CashSale(1000m) }, 1650m,
                cashReturned: 200m, debtCashCollected: 350m);
            Assert.Equal(1650m, r.ExpectedCash);   // 500 + 1000 - 200 + 350
            Assert.Equal(0m, r.Difference);
        }

        [Fact]
        public void An_Unreadable_Movement_Source_Flags_The_Figure_Incomplete()
        {
            var r = DailyCloseCalculator.Compute(500m, new[] { CashSale(1000m) }, null,
                cashReturned: null, debtCashCollected: 0m);
            Assert.False(r.CashReturnedKnown);
            Assert.False(r.ExpectedCashComplete);
        }

        [Fact]
        public void Server_Returns_Aggregate_Never_Replaces_This_Shift_Journal()
        {
            // The server sums returns over every open shift of the merchant and
            // no constraint limits a merchant to one open shift, so a bigger
            // server figure is a warning (another device, or another shift),
            // never a bigger subtraction from this drawer.
            Assert.Equal(0, DailyCloseCalculator.ReturnsCrossCheck(200m, 200m));
            Assert.Equal(1, DailyCloseCalculator.ReturnsCrossCheck(200m, 450m));
            Assert.Equal(-1, DailyCloseCalculator.ReturnsCrossCheck(200m, 50m));
            var r = DailyCloseCalculator.Compute(500m, new[] { CashSale(1000m) }, 1300m,
                cashReturned: 200m, debtCashCollected: 0m);
            Assert.Equal(1300m, r.ExpectedCash);   // journal figure, not 500+1000-450
        }

        [Fact]
        public void Journal_Totals_Are_Per_Shift_And_Idempotent_By_Ref()
        {
            using (var db = new PosLocalDb(DbPath))
            {
                db.CashMovements.Record("ret-1", "shift-1", CashMovementsLog.ReturnCash, 200m);
                db.CashMovements.Record("ret-1", "shift-1", CashMovementsLog.ReturnCash, 200m); // duplicate answer
                db.CashMovements.Record("ret-undo-1", "shift-1", CashMovementsLog.ReturnCash, -50m);
                db.CashMovements.Record("debt-1", "shift-1", CashMovementsLog.DebtCash, 350m);
                db.CashMovements.Record("debt-2", "shift-2", CashMovementsLog.DebtCash, 999m);
                db.CashMovements.Record("debt-3", null, CashMovementsLog.DebtCash, 888m);

                var totals = db.CashMovements.TotalsForShift("shift-1");
                Assert.Equal(150m, totals.CashReturned);       // 200 - 50 undone, counted once
                Assert.Equal(350m, totals.DebtCashCollected);  // other shift / no shift excluded

                db.CashMovements.RemapShift("shift-1", "server-shift-1");
                Assert.Equal(150m, db.CashMovements.TotalsForShift("server-shift-1").CashReturned);
                Assert.Equal(0m, db.CashMovements.TotalsForShift("shift-1").CashReturned);
            }
        }

        [Fact]
        public void Debt_Before_The_Journal_Is_Backfilled_From_The_Outbox_Once()
        {
            using (var db = new PosLocalDb(DbPath))
            {
                var before = OutboxPayloads.DebtPayment("cust-1", 111m, null);
                before.CreatedOfflineAt = DateTimeOffset.UtcNow.AddHours(-3);
                db.Outbox.Enqueue(before);   // collected before this shift opened

                var open = OutboxPayloads.ShiftOpen(500m);
                open.CreatedOfflineAt = DateTimeOffset.UtcNow.AddHours(-2);
                db.Outbox.Enqueue(open);

                var during = OutboxPayloads.DebtPayment("cust-1", 350m, null);
                during.CreatedOfflineAt = DateTimeOffset.UtcNow.AddHours(-1);
                db.Outbox.Enqueue(during);
                db.Outbox.MarkSynced(during.OpId);   // synced rows are kept, still counted

                Assert.True(db.CashMovements.BackfillDebtFromOutbox(open.OpId));
                Assert.Equal(350m, db.CashMovements.TotalsForShift(open.OpId).DebtCashCollected);

                // Idempotent, and a journal row for the same op never double-counts.
                db.CashMovements.Record(during.OpId, open.OpId, CashMovementsLog.DebtCash, 350m);
                Assert.True(db.CashMovements.BackfillDebtFromOutbox(open.OpId));
                Assert.Equal(350m, db.CashMovements.TotalsForShift(open.OpId).DebtCashCollected);
            }
        }

        [Fact]
        public void Backfill_Says_Unknown_For_A_Shift_This_Device_Never_Opened()
        {
            using (var db = new PosLocalDb(DbPath))
            {
                Assert.False(db.CashMovements.BackfillDebtFromOutbox("adopted-server-shift"));
            }
        }
    }
}
