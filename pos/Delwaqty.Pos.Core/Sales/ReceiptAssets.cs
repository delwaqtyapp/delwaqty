using System;
using System.IO;
using System.Net.Http;
using System.Threading.Tasks;
using Delwaqty.Pos.Core.Sync;

namespace Delwaqty.Pos.Core.Sales
{
    /// <summary>
    /// The shop's two pictures, downloaded once and cached in the data root so both work
    /// with no connection: the store logo, which prints above the receipt, and the shop's
    /// own InstaPay QR, which is only ever shown on screen to the customer (owner
    /// decision, Dec 3 17:53: the QR never prints). The till never builds a QR - it shows
    /// the merchant's own picture.
    /// </summary>
    public static class ReceiptAssets
    {
        public const string QrFileName = "receipt-instapay-qr.png";
        public const string LogoFileName = "receipt-logo.png";

        public static string QrPath(string dataRoot) { return Path.Combine(dataRoot, QrFileName); }
        public static string LogoPath(string dataRoot) { return Path.Combine(dataRoot, LogoFileName); }

        /// <summary>
        /// Refresh both pictures from the profile. Never throws; each failure keeps the
        /// cached file. The logo is fetched only over https and only from the platform's
        /// own host (a merchant-editable URL must not make the till call anywhere else).
        /// </summary>
        public static async Task RefreshAsync(SyncClient rpc, string dataRoot, ReceiptProfile profile,
                                              HttpClient logoHttp = null)
        {
            if (profile == null || string.IsNullOrEmpty(dataRoot)) return;
            try { Directory.CreateDirectory(dataRoot); } catch { return; }

            // The shop's own QR, through the storage read policy (cashier-receipts).
            if (rpc != null && !string.IsNullOrWhiteSpace(profile.InstaPayQrPath))
            {
                var bytes = await rpc.StorageDownloadAsync("cashier-receipts", profile.InstaPayQrPath)
                                      .ConfigureAwait(false);
                if (bytes != null && bytes.Length > 0) Write(QrPath(dataRoot), bytes);
            }

            // The store logo is a public URL on the platform.
            if (IsPlatformHttpsUrl(profile.LogoUrl, rpc == null ? null : rpc.BaseUrl))
            {
                try
                {
                    using (var http = logoHttp ?? new HttpClient())
                    {
                        http.Timeout = TimeSpan.FromSeconds(10);
                        var bytes = await http.GetByteArrayAsync(profile.LogoUrl).ConfigureAwait(false);
                        if (bytes != null && bytes.Length > 0) Write(LogoPath(dataRoot), bytes);
                    }
                }
                catch { /* keep the cached logo */ }
            }
        }

        /// <summary>
        /// True when the URL is https and its host is the platform project itself (or one
        /// of its storage/CDN subdomains). Anything else is never fetched.
        /// </summary>
        public static bool IsPlatformHttpsUrl(string url, string platformBaseUrl)
        {
            Uri uri, baseUri;
            if (!Uri.TryCreate((url ?? "").Trim(), UriKind.Absolute, out uri)) return false;
            if (uri.Scheme != Uri.UriSchemeHttps) return false;
            if (!Uri.TryCreate((platformBaseUrl ?? "").Trim(), UriKind.Absolute, out baseUri)) return false;
            var host = uri.Host.ToLowerInvariant();
            var allowed = baseUri.Host.ToLowerInvariant();
            return host == allowed || host.EndsWith("." + allowed, StringComparison.Ordinal);
        }

        /// <summary>The cached picture, or null when there is none.</summary>
        public static byte[] Load(string path)
        {
            try { return File.Exists(path) ? File.ReadAllBytes(path) : null; }
            catch { return null; }
        }

        private static void Write(string path, byte[] bytes)
        {
            try
            {
                var tmp = path + ".tmp";
                File.WriteAllBytes(tmp, bytes);
                if (File.Exists(path)) File.Delete(path);
                File.Move(tmp, path);
            }
            catch { /* a picture that will not cache must not break the sale */ }
        }
    }
}
