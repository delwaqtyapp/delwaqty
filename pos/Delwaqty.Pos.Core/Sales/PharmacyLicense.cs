using System;
using System.Collections.Generic;
using System.Text.Json;
using Delwaqty.Pos.Core.Licensing;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>Why medicine selling is refused, in the server's code vocabulary
    /// plus the sentence the cashier reads. A null refusal means allowed.</summary>
    public sealed class PharmacyLicenseRefusal
    {
        public string Code;
        public string Message;

        public PharmacyLicenseRefusal(string code, string message)
        {
            Code = code;
            Message = message;
        }
    }

    /// <summary>
    /// The till's sealed view of the shop's pharmacy licence (founder decision
    /// 2026-12-12: a licensed pharmacy only, with licence proof approved).
    ///
    /// The server owns the truth (PR-1: merchant_pharmacy_licenses +
    /// _pharmacy_license_approved). This context is the local mirror the
    /// medicine gate reads: merchant type + licence status + expiry, stamped
    /// beside MerchantType in ActivationState from get_my_merchant_profile,
    /// and refreshed on every sync cycle. It is a mirror, never an authority:
    /// the server re-checks every sale, so a forged local stamp buys nothing
    /// past the first push.
    ///
    /// Fail-closed allowlist, the LicenseGuard pattern: medicine sells only
    /// when the type is 'pharmacy' AND the status is exactly 'approved' AND
    /// the licence is unexpired AND the stamp was verified against the
    /// server inside the offline window. Anything else — no stamp, an
    /// unknown status, a type flip away from pharmacy — refuses medicine
    /// and leaves grocery selling untouched.
    /// </summary>
    public sealed class PharmacyLicenseContext
    {
        public const string CodeRequired = "PHARMACY_LICENSE_REQUIRED";
        public const string CodePending = "PHARMACY_LICENSE_PENDING";
        public const string CodeRevoked = "PHARMACY_LICENSE_REVOKED";
        public const string CodeRejected = "PHARMACY_LICENSE_REJECTED";
        public const string CodeExpired = "PHARMACY_LICENSE_EXPIRED";
        public const string CodeStale = "PHARMACY_LICENSE_STALE";

        /// <summary>
        /// How long an approved stamp keeps selling medicine with no server
        /// contact. افتراض (assumption, founder may narrow it — design
        /// 2026-12-12 §6 Q1): 24 hours from the last verified profile read,
        /// the LicenseRefresher 12-hour pattern doubled for a full trading
        /// day. Past it, medicine alone stops; the rest of the till sells.
        /// </summary>
        public static readonly TimeSpan OfflineVerificationWindow = TimeSpan.FromHours(24);

        public string MerchantType;
        public string Status;
        public DateTimeOffset? ExpiresAt;
        public DateTimeOffset? VerifiedAtUtc;

        /// <summary>Injectable clock for tests; null means the real UTC clock.</summary>
        public Func<DateTimeOffset> Clock;

        public DateTimeOffset Now
        {
            get { return Clock != null ? Clock() : DateTimeOffset.UtcNow; }
        }

        public bool MedicineSellingAllowed
        {
            get { return Refusal == null; }
        }

        /// <summary>The refusal in force right now, or null when medicine may sell.</summary>
        public PharmacyLicenseRefusal Refusal
        {
            get { return Evaluate(Now); }
        }

        public PharmacyLicenseRefusal Evaluate(DateTimeOffset nowUtc)
        {
            var type = (MerchantType ?? "").Trim().ToLowerInvariant();
            if (type != "pharmacy") return RequiredRefusal();

            var status = (Status ?? "").Trim().ToLowerInvariant();
            if (status == "pending" || status == "submitted")
                return new PharmacyLicenseRefusal(CodePending,
                    "إثبات ترخيص الصيدلية قيد المراجعة لسه — بيع الأدوية هيتفتح بعد الاعتماد. " +
                    "الصنف ده مش هيتباع دلوقتي.");
            if (status == "revoked")
                return new PharmacyLicenseRefusal(CodeRevoked,
                    "اعتماد ترخيص الصيدلية اتلغى — بيع الأدوية من الكاشير واقف من دلوقتي. " +
                    "الصنف ده مش هيتباع.");
            if (status == "rejected")
                return new PharmacyLicenseRefusal(CodeRejected,
                    "إثبات ترخيص الصيدلية اترفض — بيع الأدوية واقف لحد ما يتقدم إثبات جديد ويتعتمد. " +
                    "الصنف ده مش هيتباع.");
            if (status != "approved") return RequiredRefusal();
            // RED (tests-first commit): the approval path is not wired yet,
            // so an approved stamp still refuses. The next commit wires it.
            return RequiredRefusal();

            if (ExpiresAt.HasValue && ExpiresAt.Value < nowUtc)
                return new PharmacyLicenseRefusal(CodeExpired,
                    "ترخيص الصيدلية منتهي — بيع الأدوية واقف لحد تجديد الاعتماد. " +
                    "الصنف ده مش هيتباع.");

            // An approval this till never verified with the server is not an
            // approval it may sell on: the stamp must carry its verification
            // time, and the verification must be inside the offline window.
            if (!VerifiedAtUtc.HasValue || nowUtc - VerifiedAtUtc.Value > OfflineVerificationWindow)
                return new PharmacyLicenseRefusal(CodeStale,
                    "آخر تحقق من ترخيص الصيدلية عدى عليه أكتر من 24 ساعة من غير اتصال — " +
                    "وصّل الكاشير بالإنترنت عشان بيع الأدوية يكمل. باقي البيع شغال عادي.");

            return null;
        }

        private static PharmacyLicenseRefusal RequiredRefusal()
        {
            return new PharmacyLicenseRefusal(CodeRequired,
                "بيع الأدوية من الكاشير للصيدليات المرخصة بس، وبإثبات ترخيص معتمد. " +
                "الصنف ده مش هيتباع كمنتج عام — قدّم إثبات الترخيص من حساب المتجر واستنى الاعتماد.");
        }

        /// <summary>The refusal a context-less gate raises: no stamp, no sale.</summary>
        public static PharmacyLicenseRefusal NoStampRefusal()
        {
            return RequiredRefusal();
        }

        /// <summary>Read the context out of the sealed activation state.</summary>
        public static PharmacyLicenseContext FromState(ActivationState state, Func<DateTimeOffset> clock = null)
        {
            var ctx = new PharmacyLicenseContext { Clock = clock };
            if (state != null)
            {
                ctx.MerchantType = state.MerchantType;
                ctx.Status = state.PharmacyLicenseStatus;
                ctx.ExpiresAt = state.PharmacyLicenseExpiresAt;
                ctx.VerifiedAtUtc = state.PharmacyLicenseVerifiedAtUtc;
            }
            return ctx;
        }

        /// <summary>
        /// Land a fresh server answer on this context (sync-cycle refresh).
        /// A revoke that arrives here stops the next AddLine and blocks any
        /// medicine line already sitting in the open cart at Close.
        /// </summary>
        public void ApplyStamp(string merchantType, string status,
            DateTimeOffset? expiresAt, DateTimeOffset verifiedAtUtc)
        {
            MerchantType = merchantType;
            Status = status;
            ExpiresAt = expiresAt;
            VerifiedAtUtc = verifiedAtUtc;
        }

        /// <summary>Write this context back into the sealed state (beside MerchantType).</summary>
        public void StampInto(ActivationState state)
        {
            if (state == null) return;
            state.PharmacyLicenseStatus = Status;
            state.PharmacyLicenseExpiresAt = ExpiresAt;
            state.PharmacyLicenseVerifiedAtUtc = VerifiedAtUtc;
        }
    }

    /// <summary>
    /// The licence fields of a get_my_merchant_profile answer. The profile
    /// RPC returns the merchants row as jsonb; PR-1 adds the licence to that
    /// answer. Two shapes are read so the till does not break on which one
    /// PR-1 ships: flat keys (pharmacy_license_status /
    /// pharmacy_license_expires_at) and a nested pharmacy_license object
    /// ({status, expires_at}). Absent fields stay null — fail-closed.
    /// مش متحقق: the exact PR-1 field names until PR-1 lands; the PR body
    /// names the keys consumed here for alignment.
    /// </summary>
    public static class PharmacyLicenseStamp
    {
        public static bool TryParseProfile(string profileJson,
            out string status, out DateTimeOffset? expiresAt)
        {
            status = null;
            expiresAt = null;
            if (string.IsNullOrWhiteSpace(profileJson)) return false;
            try
            {
                using (var doc = JsonDocument.Parse(profileJson))
                {
                    return TryParse(doc.RootElement, out status, out expiresAt);
                }
            }
            catch (JsonException)
            {
                return false;
            }
        }

        public static bool TryParse(JsonElement profile,
            out string status, out DateTimeOffset? expiresAt)
        {
            status = null;
            expiresAt = null;
            if (profile.ValueKind != JsonValueKind.Object) return false;
            status = Str(profile, "pharmacy_license_status");
            expiresAt = Date(profile, "pharmacy_license_expires_at");
            JsonElement nested;
            if (status == null &&
                profile.TryGetProperty("pharmacy_license", out nested) &&
                nested.ValueKind == JsonValueKind.Object)
            {
                status = Str(nested, "status");
                expiresAt = Date(nested, "expires_at");
            }
            return status != null;
        }

        private static string Str(JsonElement el, string name)
        {
            JsonElement v;
            return el.TryGetProperty(name, out v) && v.ValueKind == JsonValueKind.String
                ? v.GetString() : null;
        }

        private static DateTimeOffset? Date(JsonElement el, string name)
        {
            var s = Str(el, name);
            DateTimeOffset dto;
            if (s != null && DateTimeOffset.TryParse(s, out dto)) return dto;
            return null;
        }
    }

    /// <summary>
    /// The open-cart half of a revoke: lines rung while the licence was
    /// approved must not complete once it is gone, and the rest of the cart
    /// must survive untouched (design §4). Close() is the last defence;
    /// this check runs at pay time so the cashier is told by name, before
    /// the payment dialog, exactly which lines to take off — the same
    /// shape as CartAvailabilityCheck.
    /// </summary>
    public static class MedicineCartCheck
    {
        public static List<SaleLine> BlockedLines(
            IEnumerable<SaleLine> lines, PharmacyLicenseContext license)
        {
            if (lines == null) throw new ArgumentNullException("lines");
            var blocked = new List<SaleLine>();
            if (license != null && license.MedicineSellingAllowed) return blocked;
            foreach (var line in lines)
            {
                if (line != null && MedicineGate.IsMedicine(line.DeclaredMedicine, line.Name))
                    blocked.Add(line);
            }
            return blocked;
        }

        public static string RefusalMessage(
            IReadOnlyList<SaleLine> blocked, PharmacyLicenseContext license)
        {
            if (blocked == null) throw new ArgumentNullException("blocked");
            var names = new List<string>();
            foreach (var line in blocked)
                if (line != null && !string.IsNullOrWhiteSpace(line.Name))
                    names.Add(line.Name.Trim());
            var refusal = license != null ? license.Refusal : null;
            var why = refusal != null ? refusal.Message : PharmacyLicenseContext.NoStampRefusal().Message;
            return "لا يمكن إتمام البيع: " + why +
                " الأسطر التالية أدوية: " + string.Join("، ", names) +
                ". احذفها من الفاتورة وكمل بيع الباقي — الفاتورة كما هي ولم يُسجَّل أي بيع.";
        }
    }
}
