using System;
using System.IO;
using Microsoft.Data.Sqlite;

namespace Delwaqty.Pos.Core.Licensing
{
    /// <summary>
    /// The publish sweep's pharmacy gate (1355). The sweep that publishes
    /// local/imported items at startup used to early-return on the shop
    /// type alone - but approval itself sets type='pharmacy', so a
    /// licensed pharmacy could never publish through the sweep. The gate
    /// is the license verdict the last pull stored in pos.db, read the
    /// same fail-closed way the till's own gate reads it: a missing
    /// file, a missing verdict, or any read failure is not licensed.
    /// The server trigger stays the authority; this only decides
    /// whether the sweep runs and what its creator may publish.
    /// </summary>
    public static class PharmacyPublishGate
    {
        /// <summary>
        /// True only for a pharmacy-typed shop without a currently
        /// approved license proof: its items publish nothing until the
        /// proof is approved. A licensed pharmacy publishes (medicine
        /// flagged, kept out of every customer read by the server), and
        /// any other shop publishes as before - its medicine items are
        /// refused per item by ProductCreator.
        /// </summary>
        public static bool SweepBlocked(string shopType, bool licensed)
        {
            return !licensed &&
                string.Equals(shopType, "pharmacy", StringComparison.OrdinalIgnoreCase);
        }

        /// <summary>
        /// The stored verdict for this shop in the scope's pos.db, judged
        /// now. Fail-closed on every absence, like PharmacyLicensedNow
        /// in the window: the sweep runs before the window opens the
        /// database, so it reads the file itself and never creates a
        /// schema or a verdict.
        /// </summary>
        public static bool LicensedFromFile(string posDbPath, string merchantId)
        {
            try
            {
                if (string.IsNullOrEmpty(posDbPath) || !File.Exists(posDbPath))
                    return false;
                using (var db = new SqliteConnection("Data Source=" + posDbPath))
                {
                    db.Open();
                    var store = new PharmacyLicenseStore(db, createSchema: false);
                    var state = store.Read(merchantId);
                    return state != null && state.IsLicensed(DateTimeOffset.UtcNow);
                }
            }
            catch
            {
                return false;
            }
        }
    }
}
