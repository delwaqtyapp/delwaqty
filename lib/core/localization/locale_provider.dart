import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/constants/storage_keys.dart';
import 'package:delwaqty/core/localization/dynamic_locale.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The app language selection: the locale to render in, whether a person
/// picked it by hand, and whether the first-run picker still has to ask.
///
/// The language is dynamic by default (founder order 2026-12-17): with
/// no manual choice saved, the app follows the phone's ordered locales
/// live, including a phone-language change while the app runs. A manual
/// pick is saved and wins until the person chooses "Phone language"
/// again, which clears it. The dynamic result is never written to
/// storage as if it were a manual choice.
class LocaleSelection {
  const LocaleSelection({
    required this.locale,
    required this.isManual,
    required this.needsFirstRunChoice,
  });

  final Locale locale;
  final bool isManual;

  /// True only when the phone language matched nothing supported and
  /// the first-run picker has not been answered yet.
  final bool needsFirstRunChoice;
}

final localeSelectionProvider =
    NotifierProvider<LocaleSelectionNotifier, LocaleSelection>(
      LocaleSelectionNotifier.new,
    );

/// The locale to render in, for the many call sites that only need it.
final localeProvider = Provider<Locale>(
  (ref) => ref.watch(localeSelectionProvider).locale,
);

class _LocaleChangeObserver extends WidgetsBindingObserver {
  _LocaleChangeObserver(this.onChange);

  final void Function(List<Locale>? locales) onChange;

  @override
  void didChangeLocales(List<Locale>? locales) => onChange(locales);
}

class LocaleSelectionNotifier extends Notifier<LocaleSelection> {
  bool _built = false;
  String get storageKey => StorageKeys.locale;

  String get _firstRunSeenKey => '${storageKey}_first_run_seen';

  @override
  LocaleSelection build() {
    final sharedPrefs = ref.watch(sharedPreferencesProvider);
    final observer = _LocaleChangeObserver(_onDeviceLocalesChanged);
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
      savedCode: sharedPrefs.getString(key: storageKey),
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

  /// Saves a manual choice. An unsupported code is refused outright, so
  /// storage can never hold a language the UI cannot render.
  Future<void> setLocale(Locale locale) async {
    if (!isSupportedLanguageCode(
      locale.languageCode,
      AppLocalizations.supportedLocales,
    )) {
      return;
    }
    final code = normalizeLanguageCode(locale.languageCode);
    final sharedPrefs = ref.read(sharedPreferencesProvider);
    await sharedPrefs.saveString(key: storageKey, value: code);
    await sharedPrefs.saveBool(key: _firstRunSeenKey, value: true);
    state = LocaleSelection(
      locale: Locale(code),
      isManual: true,
      needsFirstRunChoice: false,
    );
  }

  /// Clears the manual choice: the app follows the phone again, live.
  Future<void> usePhoneLanguage() async {
    final sharedPrefs = ref.read(sharedPreferencesProvider);
    await sharedPrefs.remove(key: storageKey);
    await sharedPrefs.saveBool(key: _firstRunSeenKey, value: true);
    state = _resolve(sharedPrefs);
  }
}

/// Per-app selection notifiers keep each application's language choice
/// isolated in its own sandboxed SharedPreferences namespace.
class DriverLocaleSelectionNotifier extends LocaleSelectionNotifier {
  @override
  String get storageKey => StorageKeys.driverLocale;
}

class ProviderLocaleSelectionNotifier extends LocaleSelectionNotifier {
  @override
  String get storageKey => StorageKeys.providerLocale;
}

class CustomerLocaleSelectionNotifier extends LocaleSelectionNotifier {
  @override
  String get storageKey => StorageKeys.customerLocale;
}
