import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/constants/storage_keys.dart';
import 'package:delwaqty/core/localization/dynamic_locale.dart';
import 'package:delwaqty/core/localization/locale_provider.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Admin-only language selection, independent from the main app language.
///
/// It follows the same dynamic rule as every other app (founder order
/// 2026-12-17): no manual choice means the phone language, live; a
/// manual pick is saved under the admin key and wins until "Phone
/// language" clears it. The supported set is the generated
/// `AppLocalizations.supportedLocales`, never a hand-kept ar/en pair.
final adminLocaleSelectionProvider =
    NotifierProvider<AdminLocaleSelectionNotifier, LocaleSelection>(
      AdminLocaleSelectionNotifier.new,
    );

/// The admin locale to render in.
final adminLocaleProvider = Provider<Locale>(
  (ref) => ref.watch(adminLocaleSelectionProvider).locale,
);

class _AdminLocaleChangeObserver extends WidgetsBindingObserver {
  _AdminLocaleChangeObserver(this.onChange);

  final void Function(List<Locale>? locales) onChange;

  @override
  void didChangeLocales(List<Locale>? locales) => onChange(locales);
}

class AdminLocaleSelectionNotifier extends Notifier<LocaleSelection> {
  bool _built = false;
  static const String _firstRunSeenKey =
      '${StorageKeys.adminLocale}_first_run_seen';

  @override
  LocaleSelection build() {
    final sharedPrefs = ref.watch(sharedPreferencesProvider);
    final observer = _AdminLocaleChangeObserver(_onDeviceLocalesChanged);
    WidgetsBinding.instance.addObserver(observer);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
    _built = true;
    return _resolve(sharedPrefs);
  }

  LocaleSelection _resolve(
    SharedPreferencesService sharedPrefs, {
    List<Locale>? deviceLocales,
  }) {
    final resolution = resolveDynamicLocale(
      savedCode: sharedPrefs.getString(key: StorageKeys.adminLocale),
      deviceLocales: deviceLocales ?? PlatformDispatcher.instance.locales,
      supported: AppLocalizations.supportedLocales,
    );
    final seen = sharedPrefs.getBool(key: _firstRunSeenKey);
    return LocaleSelection(
      locale: resolution.locale,
      isManual: resolution.fromSaved,
      needsFirstRunChoice:
          !resolution.fromSaved && !resolution.matched && !seen,
    );
  }

  void _onDeviceLocalesChanged(List<Locale>? locales) {
    if (!_built || state.isManual) return;
    state = _resolve(
      ref.read(sharedPreferencesProvider),
      deviceLocales: locales,
    );
  }

  Future<void> setLocale(Locale locale) async {
    if (!isSupportedLanguageCode(
      locale.languageCode,
      AppLocalizations.supportedLocales,
    )) {
      return;
    }
    final code = normalizeLanguageCode(locale.languageCode);
    final sharedPrefs = ref.read(sharedPreferencesProvider);
    await sharedPrefs.saveString(key: StorageKeys.adminLocale, value: code);
    await sharedPrefs.saveBool(key: _firstRunSeenKey, value: true);
    state = LocaleSelection(
      locale: Locale(code),
      isManual: true,
      needsFirstRunChoice: false,
    );
  }

  Future<void> usePhoneLanguage() async {
    final sharedPrefs = ref.read(sharedPreferencesProvider);
    await sharedPrefs.remove(key: StorageKeys.adminLocale);
    await sharedPrefs.saveBool(key: _firstRunSeenKey, value: true);
    state = _resolve(sharedPrefs);
  }
}
