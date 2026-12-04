import 'dart:async';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/constants/storage_keys.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Admin-only locale, independent from the main app language (STEP 18).
///
/// The Admin Command Center defaults to Arabic regardless of the app locale
/// and persists its own choice across logout/login/restarts. It is switched
/// from Admin Settings without restarting the app.
final adminLocaleProvider = NotifierProvider<AdminLocaleNotifier, Locale>(
  AdminLocaleNotifier.new,
);

class AdminLocaleNotifier extends Notifier<Locale> {
  @override
  Locale build() {
    final sharedPrefs = ref.watch(sharedPreferencesProvider);
    final saved = sharedPrefs.getString(key: StorageKeys.adminLocale);
    // 686 (R4-CAP-13): same server sync as the main locale — the admin
    // app's notifications also pick their language from users.language.
    ref.listen<AuthState>(authStateProvider, (previous, next) {
      if (next is AuthAuthenticated) {
        unawaited(syncLanguageToServer());
      }
    });
    if (ref.read(authStateProvider) is AuthAuthenticated) {
      unawaited(syncLanguageToServer());
    }
    if (saved != null) {
      return Locale(saved);
    }
    final system = PlatformDispatcher.instance.locale;
    final code = system.languageCode.toLowerCase();
    // Egypt-first: Arabic is the default; English only when the device/browser
    // locale is explicitly English (or the user picked it before).
    return code == 'en' ? const Locale('en') : const Locale('ar');
  }

  Future<void> setAdminLocale(Locale locale) async {
    if (locale.languageCode != 'ar' && locale.languageCode != 'en') {
      return;
    }
    final sharedPrefs = ref.read(sharedPreferencesProvider);
    await sharedPrefs.saveString(
      key: StorageKeys.adminLocale,
      value: locale.languageCode,
    );
    state = locale;
    unawaited(syncLanguageToServer());
  }

  /// Tells the server the language the admin app uses (set_my_language,
  /// 686). Best effort only: a language sync must never break the app,
  /// and the RPC itself is a no-op while signed out.
  Future<void> syncLanguageToServer() async {
    try {
      final client = ref.read(supabaseClientProvider);
      if (client.auth.currentUser == null) return;
      await client.rpc(
        'set_my_language',
        params: {'p_language': state.languageCode},
      );
    } catch (_) {
      // Best effort only.
    }
  }

  Future<void> toggleAdminLocale() async {
    final next = state.languageCode == 'ar'
        ? const Locale('en')
        : const Locale('ar');
    await setAdminLocale(next);
  }
}
