using System;
using System.IO;
using Delwaqty.Pos.Core.Sync;
using Xunit;

namespace Delwaqty.Pos.Core.Tests
{
    /// <summary>
    /// 857: the pull cursor. It is what makes a 15-second poll cheap, and it is the
    /// only thing between "the till heard about the change" and "the till skipped it
    /// forever", so it is tested on its own.
    /// </summary>
    public class PullCursorTests
    {
        [Fact]
        public void A_Cursor_Round_Trips_And_Survives_Reopening_The_Database()
        {
            var path = Path.Combine(Path.GetTempPath(), "pull-cursor-" + Guid.NewGuid() + ".db");
            try
            {
                using (var db = new PosLocalDb(path, importLegacy: false))
                {
                    Assert.True(db.PullCursor.Read("m1").IsEmpty);
                    db.PullCursor.Save("m1", new PullCursorStore.Cursor
                    {
                        ProductsSince = "2026-12-05T19:00:00Z",
                        CustomersSince = "2026-12-05T18:59:00Z",
                        LedgerAfter = 42,
                    });
                }
                Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();

                // Reopening is the case that matters: the till is switched off every
                // night, and a cursor kept only in memory would make every morning a
                // full pull.
                using (var db = new PosLocalDb(path, importLegacy: false))
                {
                    var c = db.PullCursor.Read("m1");
                    Assert.False(c.IsEmpty);
                    Assert.Equal("2026-12-05T19:00:00Z", c.ProductsSince);
                    Assert.Equal("2026-12-05T18:59:00Z", c.CustomersSince);
                    Assert.Equal(42L, c.LedgerAfter.Value);
                }
            }
            finally
            {
                Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
                if (File.Exists(path)) File.Delete(path);
            }
        }

        [Fact]
        public void A_Shop_With_No_Cursor_Asks_For_A_Full_Pull()
        {
            var path = Path.Combine(Path.GetTempPath(), "pull-cursor-b-" + Guid.NewGuid() + ".db");
            try
            {
                using (var db = new PosLocalDb(path, importLegacy: false))
                {
                    // A different merchant's cursor is not this merchant's cursor.
                    db.PullCursor.Save("other", new PullCursorStore.Cursor { ProductsSince = "2026-12-05T19:00:00Z" });
                    Assert.True(db.PullCursor.Read("m1").IsEmpty);
                }
            }
            finally
            {
                Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
                if (File.Exists(path)) File.Delete(path);
            }
        }

        [Fact]
        public void Clear_Forgets_The_Cursor_So_The_Next_Pull_Is_Full()
        {
            var path = Path.Combine(Path.GetTempPath(), "pull-cursor-c-" + Guid.NewGuid() + ".db");
            try
            {
                using (var db = new PosLocalDb(path, importLegacy: false))
                {
                    db.PullCursor.Save("m1", new PullCursorStore.Cursor
                    {
                        ProductsSince = "2026-12-05T19:00:00Z",
                        CustomersSince = "2026-12-05T18:59:00Z",
                        LedgerAfter = 7,
                    });
                    db.PullCursor.Clear("m1");
                    Assert.True(db.PullCursor.Read("m1").IsEmpty);
                }
            }
            finally
            {
                Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
                if (File.Exists(path)) File.Delete(path);
            }
        }
    }
}
