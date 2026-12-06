namespace Delwaqty.Pos.Wpf
{
    /// <summary>
    /// Publishable client config — the same values the Flutter apps ship in
    /// every APK (lib/config/app_config.dart). The anon key is designed to be
    /// public; data access is enforced by RLS and the merchant's sign-in.
    /// </summary>
    internal static class PosConfig
    {
        public const string SupabaseUrl = "https://bttnlkmwhorjamzemwda.supabase.co";
        public const string SupabaseAnonKey =
            "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImJ0dG5sa213aG9yamFtemVtd2RhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODQxODc4MzgsImV4cCI6MjA5OTc2MzgzOH0.IsksTaJz-k9Gbc-6f7Is6HxWd0wOZRhSGpYI00gYkH4";

        public const string AppVersion = "1.0.0";

        /// <summary>
        /// Monotonic OTA build number, compared against this runtime's
        /// cashier channel ("cashier-net8" or "cashier-net48") of the release
        /// manifest (versions.json). The workflow stamps it from the run
        /// number; local builds keep 0 and always look out of date when a
        /// channel is published.
        /// </summary>
        public const int OtaBuildNumber = 0;

        public const string BuildFlavor = "Retail";
        public const string DefaultTitle = "دلوقتي كاشير";
        public const string ExeName = "DelwaqtyShopPos";

        /// <summary>How often the background sync flushes the outbox and pulls.</summary>
        public const int SyncIntervalSeconds = 60;
        /// <summary>857: the catalog/customer poll. Shorter than the sync tick on
        /// purpose - the pull is cheap now that it only asks for changes, and a price
        /// edited on another device should reach the till in seconds, while the push
        /// and the license refresh stay on the 60-second tick.</summary>
        public const int PullIntervalSeconds = 15;
    }
}
