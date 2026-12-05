import 'dart:async';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/constants/storage_keys.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

final localeProvider = NotifierProvider<LocaleNotifier, Locale>(
  LocaleNotifier.new,
);

class LocaleNotifier extends Notifier<Locale> {
  String get storageKey => StorageKeys.locale;

  @override
  Locale build() {
    final sharedPrefs = ref.watch(sharedPreferencesProvider);
    final savedLocale = sharedPrefs.getString(key: storageKey);
    // 686 (R4-CAP-13): tell the server the language the app actually
    // uses, so notifications arrive in it. The server's users.language
    // defaulted to 'en' and nothing ever synced it, so every user read
    // as English even though the app itself is Arabic-first.
    ref.listen<AuthState>(authStateProvider, (previous, next) {
      if (next is AuthAuthenticated) {
        unawaited(syncLanguageToServer());
      }
    });
    if (ref.read(authStateProvider) is AuthAuthenticated) {
      unawaited(syncLanguageToServer());
    }
    if (savedLocale != null) {
      return Locale(savedLocale);
    }
    final system = PlatformDispatcher.instance.locale;
    final code = system.languageCode.toLowerCase();
    // Egypt-first: Arabic is the default; English only when the device/browser
    // locale is explicitly English (or the user picked it before).
    return code == 'en' ? const Locale('en') : const Locale('ar');
  }

  Future<void> setLocale(Locale locale) async {
    final sharedPrefs = ref.read(sharedPreferencesProvider);
    await sharedPrefs.saveString(key: storageKey, value: locale.languageCode);
    state = locale;
    unawaited(syncLanguageToServer());
  }

  /// Tells the server the language this app uses (set_my_language, 686).
  /// Best effort only: a language sync must never break the app, and the
  /// RPC itself is a no-op while signed out.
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

  Future<void> toggleLocale() async {
    final newLocale = state.languageCode == 'ar'
        ? const Locale('en')
        : const Locale('ar');
    await setLocale(newLocale);
  }
}

/// Per-app locale notifiers keep each application's language choice isolated
/// in its own sandboxed SharedPreferences namespace.
class DriverLocaleNotifier extends LocaleNotifier {
  @override
  String get storageKey => StorageKeys.driverLocale;
}

class ProviderLocaleNotifier extends LocaleNotifier {
  @override
  String get storageKey => StorageKeys.providerLocale;
}

class CustomerLocaleNotifier extends LocaleNotifier {
  @override
  String get storageKey => StorageKeys.customerLocale;
}
