using System;
using System.Net.Http;
using System.Text.Json;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Protection;
using Delwaqty.Pos.Core.Sync;

namespace Delwaqty.Pos.Core.Staff
{
    public enum DeviceRegistrationOutcome
    {
        /// <summary>A credential is now loaded on the client (stored earlier or just registered).</summary>
        Ready = 0,
        /// <summary>Another till of this shop already has that name: ask for a different one.</summary>
        NameTaken = 1,
        /// <summary>The shop is at its device limit (plan).</summary>
        NoRoom = 2,
        /// <summary>Not the shop owner, or the shop is not entitled: the server said no.</summary>
        NotAllowed = 3,
        /// <summary>The owner session is expired or revoked (HTTP 401): sign in again.</summary>
        SessionExpired = 6,
        /// <summary>The sealed store failed (locked profile, crypto error, full disk). Nothing was registered or kept.</summary>
        StoreFailed = 7,
        /// <summary>A credential is on this PC and cannot be read. Nothing was registered: registering
        /// now would abandon the proof the server holds for this till.</summary>
        CredentialUnreadable = 8,
        Network = 4,
        BadResponse = 5,
    }

    /// <summary>
    /// Makes sure this PC holds its device credential. The credential is registered once by
    /// the OWNER (the secret is shown once by the server), sealed to this Windows user and
    /// loaded onto the SyncClient so staff sessions can push and close. Never throws.
    /// </summary>
    public static class DeviceRegistrar
    {
        /// <summary>Owner-facing Arabic text for a failed outcome; null when Ready.</summary>
        public static string MessageFor(DeviceRegistrationOutcome outcome)
        {
            switch (outcome)
            {
                case DeviceRegistrationOutcome.Ready: return null;
                // Truth, not "pick another name": the old row may be another machine, so the
                // server never hands its secret back. The owner must remove it first.
                case DeviceRegistrationOutcome.NameTaken:
                    return "هذا الاسم مسجل بالفعل لجهاز آخر. احذف الجهاز القديم من قائمة الأجهزة أولا ثم سجل هذا الجهاز.";
                case DeviceRegistrationOutcome.NoRoom: return "وصلت للحد الأقصى من الأجهزة في باقتك.";
                case DeviceRegistrationOutcome.SessionExpired: return "انتهت الجلسة. سجّل الدخول من جديد.";
                case DeviceRegistrationOutcome.NotAllowed: return "تسجيل الجهاز متاح لصاحب المحل فقط.";
                case DeviceRegistrationOutcome.StoreFailed: return "تعذر حفظ بيانات الجهاز على هذا الكمبيوتر. حاول مرة أخرى.";
                // Not "register again": that is the one thing that loses the device for good.
                case DeviceRegistrationOutcome.CredentialUnreadable:
                    return "بيانات هذا الجهاز موجودة على الكمبيوتر لكن لا يمكن قراءتها، ولن يسجل البرنامج جهازا جديدا حتى لا يفقد الجهاز الحالي. لا تحذف الملف وأرسله للدعم.";
                case DeviceRegistrationOutcome.Network: return "لا يوجد اتصال بالإنترنت.";
                default: return "حدث خطأ غير متوقع. حاول لاحقا.";
            }
        }

        public static Task<DeviceRegistrationOutcome> EnsureAsync(
            SyncClient rpc, string credPath, ILocalProtector protector,
            string merchantId, string deviceName, string branchId)
        {
            return EnsureAsync(rpc, credPath, () => protector, merchantId, deviceName, branchId);
        }

        /// <summary>The protector is built lazily inside the guard: creating it can fail too.</summary>
        public static async Task<DeviceRegistrationOutcome> EnsureAsync(
            SyncClient rpc, string credPath, Func<ILocalProtector> protectorFactory,
            string merchantId, string deviceName, string branchId)
        {
            try
            {
                return await EnsureCoreAsync(rpc, credPath, protectorFactory, merchantId, deviceName, branchId)
                    .ConfigureAwait(false);
            }
            catch (Exception)
            {
                return DeviceRegistrationOutcome.StoreFailed;
            }
        }

        private static async Task<DeviceRegistrationOutcome> EnsureCoreAsync(
            SyncClient rpc, string credPath, Func<ILocalProtector> protectorFactory,
            string merchantId, string deviceName, string branchId)
        {
            var protector = protectorFactory();
            var have = DeviceCredentialStore.Load(credPath, protector, out var unreadable);
            // Stop, do not enrol: a new registration abandons the credential the server holds
            // for this till, and the old row stays at the shop counting against the plan.
            if (unreadable) return DeviceRegistrationOutcome.CredentialUnreadable;
            if (have != null)
            {
                rpc.DeviceId = have.DeviceId;
                rpc.DeviceSecret = have.Secret;
                return DeviceRegistrationOutcome.Ready;
            }
            string json;
            try
            {
                json = await rpc.RegisterDevice(merchantId, deviceName, branchId).ConfigureAwait(false);
            }
            catch (RpcException ex)
            {
                var body = ex.Body ?? "";
                if (body.IndexOf("DEVICE_NAME_TAKEN", StringComparison.Ordinal) >= 0) return DeviceRegistrationOutcome.NameTaken;
                if (ex.StatusCode == 401) return DeviceRegistrationOutcome.SessionExpired;
                if (body.IndexOf("NOT_ALLOWED", StringComparison.Ordinal) >= 0 ||
                    ex.StatusCode == 403) return DeviceRegistrationOutcome.NotAllowed;
                if (body.IndexOf("LIMIT_REACHED", StringComparison.Ordinal) >= 0) return DeviceRegistrationOutcome.NoRoom;
                return DeviceRegistrationOutcome.BadResponse;
            }
            catch (HttpRequestException)
            {
                return DeviceRegistrationOutcome.Network;
            }
            catch (TaskCanceledException)
            {
                return DeviceRegistrationOutcome.Network;
            }
            try
            {
                using (var doc = JsonDocument.Parse(json))
                {
                    JsonElement id, sec;
                    if (!doc.RootElement.TryGetProperty("device_id", out id) || id.ValueKind != JsonValueKind.String ||
                        !doc.RootElement.TryGetProperty("device_secret", out sec) || sec.ValueKind != JsonValueKind.String)
                        return DeviceRegistrationOutcome.BadResponse;
                    var cred = new DeviceCredential { DeviceId = id.GetString(), Secret = sec.GetString(), Name = deviceName };
                    // Save first: the secret is shown once, so losing it means a new registration.
                    DeviceCredentialStore.Save(credPath, cred, protector);
                    rpc.DeviceId = cred.DeviceId;
                    rpc.DeviceSecret = cred.Secret;
                    return DeviceRegistrationOutcome.Ready;
                }
            }
            catch (JsonException) { return DeviceRegistrationOutcome.BadResponse; }
        }
    }
}
