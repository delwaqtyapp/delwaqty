using System;
using System.IO;
using System.Threading.Tasks;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// Gets the transfer reference and the customer's transfer picture onto the server
    /// after the sale has already synced (670). Runs on every sync pass: whatever fails
    /// stays in payment_meta and is retried, so a flaky connection delays the proof but
    /// never loses it and never blocks the sale.
    /// </summary>
    public static class PaymentProofSync
    {
        public const string Bucket = "cashier-payment-proofs";
        /// <summary>The bucket's own limit (670); a bigger file is not even attempted.</summary>
        public const int MaxBytes = 3 * 1024 * 1024;
        /// <summary>After this long without the server taking a picture, the picture is given up on (never the
        /// reference), so a permanently refused picture does not retry for ever. Offline time is not a failure
        /// before then: a till can be offline for days.</summary>
        public static readonly TimeSpan GiveUpAfter = TimeSpan.FromDays(7);

        /// <summary>Checked when the cashier picks the file: null when fine, else the message to show.</summary>
        public static string CheckFile(string path)
        {
            try
            {
                if (string.IsNullOrWhiteSpace(path) || !File.Exists(path)) return "الملف غير موجود";
                var ext = (Path.GetExtension(path) ?? "").ToLowerInvariant();
                if (ext != ".jpg" && ext != ".jpeg" && ext != ".png") return "الصورة يجب أن تكون JPG أو PNG";
                var len = new FileInfo(path).Length;
                if (len == 0) return "الملف فارغ";
                if (len > MaxBytes) return "حجم الصورة أكبر من 3 ميجابايت، اختر صورة أصغر";
                return null;
            }
            catch (Exception) { return "تعذر قراءة الملف"; }
        }

        /// <summary>Returns how many rows the server accepted this pass. Never throws.</summary>
        public static async Task<int> FlushAsync(SyncClient rpc, PaymentMetaStore store, string merchantId, int max = 20)
        {
            if (rpc == null || store == null || string.IsNullOrEmpty(merchantId)) return 0;
            // The server requires the till's device on this record (670). Until the till is
            // registered, the rows wait - they are not lost and nothing is sent without it.
            if (string.IsNullOrEmpty(rpc.DeviceId) || string.IsNullOrEmpty(rpc.DeviceSecret)) return 0;
            var accepted = 0;
            foreach (var entry in store.Pending(max))
            {
                try
                {
                    var serverPath = entry.ProofServer;
                    if (!string.IsNullOrEmpty(entry.ProofLocal) && File.Exists(entry.ProofLocal))
                    {
                        var bytes = File.ReadAllBytes(entry.ProofLocal);
                        if (bytes.Length == 0 || bytes.Length > MaxBytes)
                        {
                            // Can never be sent: keep the reference, drop the picture.
                            TryDelete(entry.ProofLocal);
                            store.DropProof(entry.OpId, entry.Index);
                            if (string.IsNullOrWhiteSpace(entry.TransferRef)) { store.MarkFailed(entry.OpId, entry.Index); continue; }
                            serverPath = null;
                        }
                        else
                        {
                        serverPath = merchantId + "/" + entry.OpId + "/proof-" + entry.Index + Extension(entry.ProofLocal);
                        if (!await rpc.StorageUploadAsync(Bucket, serverPath, bytes, ContentType(entry.ProofLocal))
                                        .ConfigureAwait(false))
                        { GiveUpIfOld(store, entry); continue; }   // stays pending; a later pass retries the same path
                        // The picture is in place: record that before the call, so a failed
                        // call retries only the call and never uploads the same object twice.
                        store.MarkUploaded(entry.OpId, entry.Index, serverPath);
                        TryDelete(entry.ProofLocal);
                        }
                    }
                    else if (string.IsNullOrEmpty(serverPath) && !string.IsNullOrEmpty(entry.ProofLocal))
                    {
                        // The local copy vanished before it was uploaded: it can never be sent.
                        store.DropProof(entry.OpId, entry.Index);
                        if (string.IsNullOrWhiteSpace(entry.TransferRef)) { store.MarkFailed(entry.OpId, entry.Index); continue; }
                    }
                    if (!await rpc.PaymentProofSet(merchantId, entry.OpId, entry.Method, entry.Amount,
                                                   entry.TransferRef, serverPath, entry.Index).ConfigureAwait(false))
                    { GiveUpIfOld(store, entry); continue; }
                    store.MarkDone(entry.OpId, entry.Index, serverPath);
                    accepted++;
                    TryDelete(entry.ProofLocal);
                }
                catch
                {
                    // One bad row must not stop the others or the sale sync.
                }
            }
            return accepted;
        }

        private static void GiveUpIfOld(PaymentMetaStore store, PaymentMetaStore.Entry entry)
        {
            if (DateTimeOffset.UtcNow - entry.Created <= GiveUpAfter) return;
            // Never drop a transfer reference: after the wait only the PICTURE gives up and
            // the reference stays queued until it syncs. A row with nothing else is closed.
            if (string.IsNullOrWhiteSpace(entry.TransferRef)) store.MarkFailed(entry.OpId, entry.Index);
            else store.GiveUpPicture(entry.OpId, entry.Index);
        }

        private static string Extension(string path)
        {
            var ext = (Path.GetExtension(path) ?? "").ToLowerInvariant();
            if (ext == ".png") return ".png";
            if (ext == ".jpeg") return ".jpeg";
            return ".jpg";
        }

        private static string ContentType(string path)
        {
            return Extension(path) == ".png" ? "image/png" : "image/jpeg";
        }

        private static void TryDelete(string path)
        {
            try { if (!string.IsNullOrEmpty(path) && File.Exists(path)) File.Delete(path); }
            catch (IOException) { }
        }
    }
}
