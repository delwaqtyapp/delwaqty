using System;
using System.Globalization;
using Microsoft.Data.Sqlite;

namespace Delwaqty.Pos.Core.Licensing
{
    /// <summary>
    /// The till's copy of the server's pharmacy-license verdict for this shop
    /// (migration 1355). The server is the authority: it refuses a medicine
    /// sale, a medicine product and a cashier activation for any shop without
    /// an approved license proof, whatever this till believed. This state
    /// exists so the till can refuse early and in Arabic, and so a licensed
    /// pharmacy can keep selling through a short outage.
    ///
    /// Fail-closed, like LicenseGuard: a state that is missing, not approved,
    /// expired, or verified too long ago is not a license. The offline window
    /// is 24 hours from the last pull that carried the verdict (server_time):
    /// a revocation the till has not heard about yet can therefore keep
    /// ringing locally for at most that long, and the server refuses the sale
    /// when it arrives (PHARMACY_LICENSE_REVOKED, terminal). The window is a
    /// named constant because the owner may narrow it; narrowing it is a
    /// one-line change here and changes nothing on the server.
    /// </summary>
    public sealed class PharmacyLicenseState
    {
        public const int OfflineWindowHours = 24;

        /// <summary>none, submitted, approved or revoked, as the server named it.</summary>
        public string Status;
        /// <summary>The server's own approved verdict (status, expiry and shop standing folded in).</summary>
        public bool Approved;
        /// <summary>The license expiry date the proof carries, or null when it carries none.</summary>
        public DateTime? ExpiresOn;
        /// <summary>server_time of the pull that carried this verdict.</summary>
        public DateTimeOffset LastVerifiedAt;

        public bool IsLicensed(DateTimeOffset nowUtc)
        {
            // MUTATION M1 (ignore-revocation probe, reverted next commit):
            // a revoked verdict is treated as still approved.
            var revoked = string.Equals(Status, "revoked", StringComparison.OrdinalIgnoreCase);
            if (!Approved && !revoked) return false;
            if (!revoked && !string.Equals(Status, "approved", StringComparison.OrdinalIgnoreCase)) return false;
            if (LastVerifiedAt == default(DateTimeOffset)) return false;
            if (ExpiresOn.HasValue && ExpiresOn.Value.Date < nowUtc.UtcDateTime.Date) return false;
            var age = nowUtc - LastVerifiedAt;
            // A till clock more than an hour behind the server's is not a
            // verification either: a clock set backwards would otherwise keep
            // a revoked license "fresh" forever. Both directions fail closed.
            if (age < TimeSpan.FromHours(-1)) return false;
            if (age > TimeSpan.FromHours(OfflineWindowHours)) return false;
            return true;
        }

        public static DateTime? ParseExpiry(string text)
        {
            if (string.IsNullOrWhiteSpace(text)) return null;
            DateTime d;
            if (DateTime.TryParse(text, CultureInfo.InvariantCulture,
                    DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out d))
                return d.Date;
            return null;
        }

        public static DateTimeOffset ParseVerifiedAt(string serverTime, DateTimeOffset fallback)
        {
            DateTimeOffset t;
            if (!string.IsNullOrWhiteSpace(serverTime) &&
                DateTimeOffset.TryParse(serverTime, CultureInfo.InvariantCulture,
                    DateTimeStyles.AssumeUniversal, out t))
                return t;
            return fallback;
        }
    }

    /// <summary>
    /// Where the last pharmacy-license verdict lives between pulls, keyed by
    /// merchant like PullCursorStore: a shop switch must not inherit the
    /// previous shop's license. Saved only from a pull that came back ok:true
    /// and carried the verdict; a failed pull leaves the previous verdict in
    /// place to age out on its own.
    /// </summary>
    public sealed class PharmacyLicenseStore
    {
        private readonly SqliteConnection _db;

        public PharmacyLicenseStore(SqliteConnection db, bool createSchema = true)
        {
            _db = db;
            if (!createSchema) return;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "CREATE TABLE IF NOT EXISTS pharmacy_license (" +
                    " merchant_id TEXT PRIMARY KEY," +
                    " status TEXT," +
                    " approved INTEGER NOT NULL DEFAULT 0," +
                    " expires_at TEXT," +
                    " last_verified_at TEXT);";
                cmd.ExecuteNonQuery();
            }
        }

        private SqliteCommand Cmd()
        {
            return _db.CreateCommand();
        }

        public PharmacyLicenseState Read(string merchantId)
        {
            if (string.IsNullOrEmpty(merchantId)) return null;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "SELECT status, approved, expires_at, last_verified_at" +
                    " FROM pharmacy_license WHERE merchant_id = $m;";
                cmd.Parameters.AddWithValue("$m", merchantId);
                using (var r = cmd.ExecuteReader())
                {
                    if (!r.Read()) return null;
                    var s = new PharmacyLicenseState
                    {
                        Status = r.IsDBNull(0) ? null : r.GetString(0),
                        Approved = !r.IsDBNull(1) && r.GetInt64(1) != 0,
                        ExpiresOn = r.IsDBNull(2) ? (DateTime?)null
                            : PharmacyLicenseState.ParseExpiry(r.GetString(2)),
                    };
                    DateTimeOffset t;
                    if (!r.IsDBNull(3) && DateTimeOffset.TryParse(r.GetString(3),
                            CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out t))
                        s.LastVerifiedAt = t;
                    return s;
                }
            }
        }

        /// <summary>Only call this with a verdict a pull returned on ok:true.</summary>
        public void Save(string merchantId, PharmacyLicenseState s)
        {
            if (string.IsNullOrEmpty(merchantId) || s == null) return;
            using (var cmd = Cmd())
            {
                cmd.CommandText =
                    "INSERT INTO pharmacy_license" +
                    " (merchant_id, status, approved, expires_at, last_verified_at)" +
                    " VALUES ($m, $s, $a, $e, $v)" +
                    " ON CONFLICT(merchant_id) DO UPDATE SET" +
                    " status = excluded.status," +
                    " approved = excluded.approved," +
                    " expires_at = excluded.expires_at," +
                    " last_verified_at = excluded.last_verified_at;";
                cmd.Parameters.AddWithValue("$m", merchantId);
                cmd.Parameters.AddWithValue("$s", (object)s.Status ?? DBNull.Value);
                cmd.Parameters.AddWithValue("$a", s.Approved ? 1 : 0);
                cmd.Parameters.AddWithValue("$e", s.ExpiresOn.HasValue
                    ? (object)s.ExpiresOn.Value.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture)
                    : DBNull.Value);
                cmd.Parameters.AddWithValue("$v",
                    s.LastVerifiedAt.ToString("o", CultureInfo.InvariantCulture));
                cmd.ExecuteNonQuery();
            }
        }

        /// <summary>Forget the verdict: the gate closes until the next pull (a shop switch).</summary>
        public void Clear(string merchantId)
        {
            if (string.IsNullOrEmpty(merchantId)) return;
            using (var cmd = Cmd())
            {
                cmd.CommandText = "DELETE FROM pharmacy_license WHERE merchant_id = $m;";
                cmd.Parameters.AddWithValue("$m", merchantId);
                cmd.ExecuteNonQuery();
            }
        }
    }

    /// <summary>
    /// Why medicine is refused right now, in the server's code vocabulary
    /// plus the sentence the cashier reads. Presentation only: whether
    /// medicine may sell is decided by PharmacyLicenseState.IsLicensed
    /// alone, and this class never widens it — it only names the refusal
    /// IsLicensed already reached, so a revoked proof, a proof still
    /// waiting, an expired one and a stale verification each get their
    /// own sentence instead of one generic line.
    /// </summary>
    public sealed class PharmacyLicenseRefusal
    {
        public const string CodeRequired = "PHARMACY_LICENSE_REQUIRED";
        public const string CodePending = "PHARMACY_LICENSE_PENDING";
        public const string CodeRevoked = "PHARMACY_LICENSE_REVOKED";
        public const string CodeExpired = "PHARMACY_LICENSE_EXPIRED";
        public const string CodeStale = "PHARMACY_LICENSE_STALE";

        public string Code;
        public string Message;

        public PharmacyLicenseRefusal(string code, string message)
        {
            Code = code;
            Message = message;
        }

        /// <summary>The refusal in force, or null when the state is licensed.</summary>
        public static PharmacyLicenseRefusal For(PharmacyLicenseState state, DateTimeOffset nowUtc)
        {
            if (state != null && state.IsLicensed(nowUtc)) return null;
            if (state != null)
            {
                var status = (state.Status ?? "").Trim().ToLowerInvariant();
                if (status == "revoked")
                    return new PharmacyLicenseRefusal(CodeRevoked,
                        "اعتماد ترخيص الصيدلية اتلغى — بيع الأدوية من الكاشير واقف من دلوقتي. " +
                        "الصنف ده مش هيتباع.");
                if (status == "submitted")
                    return new PharmacyLicenseRefusal(CodePending,
                        "إثبات ترخيص الصيدلية قيد المراجعة لسه — بيع الأدوية هيتفتح بعد الاعتماد. " +
                        "الصنف ده مش هيتباع دلوقتي.");
                if (state.Approved && status == "approved")
                {
                    // Approved on the server, closed here by the calendar:
                    // the proof expired, or its last verification aged out
                    // of the offline window (or the till clock is wrong,
                    // which IsLicensed also fails closed on).
                    if (state.ExpiresOn.HasValue &&
                        state.ExpiresOn.Value.Date < nowUtc.UtcDateTime.Date)
                        return new PharmacyLicenseRefusal(CodeExpired,
                            "ترخيص الصيدلية منتهي — بيع الأدوية واقف لحد تجديد الاعتماد. " +
                            "الصنف ده مش هيتباع.");
                    return new PharmacyLicenseRefusal(CodeStale,
                        "آخر تحقق من ترخيص الصيدلية عدى عليه أكتر من 24 ساعة من غير اتصال — " +
                        "وصّل الكاشير بالإنترنت عشان بيع الأدوية يكمل. باقي البيع شغال عادي.");
                }
            }
            return new PharmacyLicenseRefusal(CodeRequired,
                Delwaqty.Pos.Core.Sales.MedicineGate.RefusalText);
        }
    }

    /// <summary>
    /// The activation stamp: the pull verdict copied into the sealed
    /// ActivationState beside MerchantType, so the activation record
    /// itself carries the license evidence this till last verified.
    ///
    /// One stamp source: a verdict a sync pull returned (the
    /// pharmacy_license object, read by PullApplier). Nothing else stamps
    /// — not the merchant profile, not the device link, not a status a
    /// screen happened to read. The stamp carries the server's approved
    /// flag with it, and FromState hands back a PharmacyLicenseState
    /// judged by the same IsLicensed: status and expiry alone never
    /// license, here or anywhere else.
    /// </summary>
    public static class PharmacyLicenseStamp
    {
        /// <summary>Write a pull verdict into the sealed state. Null verdict: no stamp.</summary>
        public static void StampInto(ActivationState state, PharmacyLicenseState verdict)
        {
            if (state == null || verdict == null) return;
            state.PharmacyLicenseApproved = verdict.Approved;
            state.PharmacyLicenseStatus = verdict.Status;
            state.PharmacyLicenseExpiresAt = verdict.ExpiresOn.HasValue
                ? new DateTimeOffset(DateTime.SpecifyKind(verdict.ExpiresOn.Value, DateTimeKind.Utc))
                : (DateTimeOffset?)null;
            state.PharmacyLicenseVerifiedAtUtc = verdict.LastVerifiedAt;
        }

        /// <summary>The stamped verdict, or null when the state carries no stamp.</summary>
        public static PharmacyLicenseState FromState(ActivationState state)
        {
            if (state == null) return null;
            // A seal written before the stamp existed carries none of
            // these: no stamp, and the gate stays closed until a pull
            // stamps one.
            if (state.PharmacyLicenseStatus == null &&
                !state.PharmacyLicenseApproved &&
                !state.PharmacyLicenseVerifiedAtUtc.HasValue)
                return null;
            return new PharmacyLicenseState
            {
                Status = state.PharmacyLicenseStatus,
                Approved = state.PharmacyLicenseApproved,
                ExpiresOn = state.PharmacyLicenseExpiresAt.HasValue
                    ? state.PharmacyLicenseExpiresAt.Value.UtcDateTime.Date
                    : (DateTime?)null,
                LastVerifiedAt = state.PharmacyLicenseVerifiedAtUtc.HasValue
                    ? state.PharmacyLicenseVerifiedAtUtc.Value
                    : default(DateTimeOffset),
            };
        }
    }
}
