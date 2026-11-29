import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/logout_guard_client.dart';
import 'package:delwaqty/services/supabase/auth_link_guard.dart';
import 'package:delwaqty/config/supabase_config.dart';
import 'package:delwaqty/features/_shared/auth/presentation/recovery_state.dart';

/// Initializes and configures the Supabase client.
///
/// Call [initialize] before using any Supabase services.
/// Uses environment variables for configuration.
abstract final class SupabaseInitializer {
  static bool _initialized = false;

  /// Initializes the Supabase client with configuration from [SupabaseConfig].
  ///
  /// Bounded by a timeout so a slow/unreachable network can never hang
  /// app startup. The caller decides how to surface the failure.
  static Future<void> initialize() async {
    if (_initialized) return;

    // A cold start from a password-recovery link is consumed inside initialize.
    await RecoveryGate.armFromLaunchLink();
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.anonKey,
      httpClient: LogoutGuardClient(),
      // The session persists across restarts (SharedPreferences) and the
      // token auto-refreshes. PKCE is pinned explicitly, and the SDK's own
      // deep-link observer is off: AuthLinkGuard exchanges only links that
      // carry a PKCE code (a fragment #access_token link would otherwise sign
      // this device into someone else's account).
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
        detectSessionInUri: false,
      ),
    ).timeout(const Duration(seconds: 10));
    await AuthLinkGuard.start(Supabase.instance.client.auth)
        .timeout(const Duration(seconds: 8), onTimeout: () {});

    _initialized = true;
  }

  /// Returns the initialized Supabase client.
  static SupabaseClient get client => Supabase.instance.client;

  /// Returns the current authenticated user.
  static User? get currentUser => client.auth.currentUser;

  /// Returns whether a user is currently authenticated.
  static bool get isAuthenticated => currentUser != null;
}
