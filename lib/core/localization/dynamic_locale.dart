import 'dart:ui';

/// Dynamic language resolution: the app language follows the phone unless
/// the user picked one by hand.
///
/// Founder order 2026-12-17: «مش هيبقى فيه افتراضى التطبيق هيكون ديناميكى
/// على حسب لغه الهاتف» — there is no announced default. The resolution
/// order is:
///
/// 1. A saved manual choice, when it names a supported language. A saved
///    code that is not supported (a removed language, a corrupt value) is
///    ignored as if it were absent.
/// 2. The phone's ordered locale list ([deviceLocales]): the first entry
///    whose language code names a supported language wins (ru-RU -> ru,
///    ar-EG -> ar). The supported set is bare language codes, so this
///    pass matches on language code alone; script only enters in the
///    family table below (Serbian Latin). A later exact preference
///    always beats an earlier family guess, so a phone set to
///    [Bulgarian, English] gets English, not Russian.
/// 3. An explicit family/script table for unsupported languages: an
///    unsupported Cyrillic language resolves to Russian, an unsupported
///    Arabic-script language to Arabic, an unsupported Germanic Latin
///    language (Dutch, Afrikaans, Frisian, Luxembourgish, Swiss German)
///    to German, and an unsupported Slavic Latin language (Czech,
///    Slovak, Croatian, Slovenian, Bosnian, Serbian Latin) to Polish.
/// 4. No match at all: English as a silent technical fallback
///    ([DynamicLocaleResolution.matched] is false), and the first-run
///    language picker is shown with every language named in itself.
///
/// The dynamic result is never written back as a manual choice; only an
/// explicit pick in the language picker is saved.
class DynamicLocaleResolution {
  const DynamicLocaleResolution({
    required this.locale,
    required this.fromSaved,
    required this.matched,
  });

  /// The language to render in.
  final Locale locale;

  /// True when [locale] came from a saved manual choice.
  final bool fromSaved;

  /// True when a device locale matched a supported language directly or
  /// through the family/script table. False only for the silent English
  /// fallback, which is the one case that asks the user to choose.
  final bool matched;
}

/// Every language the app ships, in picker display order. The supported
/// set itself comes from the generated `AppLocalizations.supportedLocales`;
/// this list only fixes the order a person reads them in.
const List<String> kLanguageDisplayOrder = <String>[
  'ar',
  'en',
  'ru',
  'de',
  'uk',
  'it',
  'pl',
];

/// Each language named in itself, for pickers and the first-run screen.
/// A person who cannot read the current UI language can still find their
/// own name in this list.
const Map<String, String> kLanguageAutonyms = <String, String>{
  'ar': 'العربية',
  'en': 'English',
  'ru': 'Русский',
  'de': 'Deutsch',
  'uk': 'Українська',
  'it': 'Italiano',
  'pl': 'Polski',
};

/// Legacy ISO codes some platforms still report, mapped to the modern
/// code before matching.
const Map<String, String> _legacyLanguageCodes = <String, String>{
  'iw': 'he',
  'in': 'id',
  'ji': 'yi',
  'jw': 'jv',
};

/// Languages whose default script is Cyrillic. An unsupported one
/// resolves to Russian, the supported Cyrillic language with the widest
/// reach among Egypt's residents and visitors.
const Set<String> _cyrillicLanguages = <String>{
  'ab',
  'ady',
  'alt',
  'av',
  'ba',
  'be',
  'bg',
  'bxr',
  'ce',
  'dar',
  'inh',
  'kbd',
  'kk',
  'kom',
  'krc',
  'ky',
  'lbe',
  'lez',
  'mhr',
  'mk',
  'mn',
  'mrj',
  'os',
  'sah',
  'sr',
  'tab',
  'tg',
  'tt',
  'tyv',
  'udm',
};

/// Languages written in the Arabic script by default. An unsupported one
/// resolves to Arabic.
const Set<String> _arabicScriptLanguages = <String>{
  'azb',
  'bal',
  'ckb',
  'fa',
  'glk',
  'ks',
  'lrc',
  'mzn',
  'ps',
  'sd',
  'skr',
  'ug',
  'ur',
};

/// Unsupported Germanic Latin languages that resolve to German. The
/// Scandinavian languages are deliberately absent: their speakers are
/// served by the English fallback and the first-run picker rather than
/// by a German guess.
const Set<String> _germanicToGerman = <String>{
  'af',
  'fy',
  'gsw',
  'lb',
  'nds',
  'nl',
};

/// Unsupported Slavic Latin languages that resolve to Polish.
const Set<String> _slavicLatinToPolish = <String>{'bs', 'cs', 'hr', 'sk', 'sl'};

/// Normalizes a raw language tag or code to a lowercase language code:
/// `ar_EG` -> `ar`, `RU-ru` -> `ru`, legacy `iw` -> `he`.
String normalizeLanguageCode(String raw) {
  final first = raw.trim().toLowerCase().replaceAll('_', '-').split('-').first;
  return _legacyLanguageCodes[first] ?? first;
}

/// True when [code] (after normalization) is one of [supported].
bool isSupportedLanguageCode(String code, List<Locale> supported) {
  final normalized = normalizeLanguageCode(code);
  return supported.any(
    (locale) => normalizeLanguageCode(locale.languageCode) == normalized,
  );
}

String? _effectiveScript(Locale locale) {
  final script = locale.scriptCode;
  if (script != null && script.isNotEmpty) return script;
  final code = normalizeLanguageCode(locale.languageCode);
  if (_cyrillicLanguages.contains(code)) return 'Cyrl';
  if (_arabicScriptLanguages.contains(code)) return 'Arab';
  return null;
}

/// The family/script fallback for one unsupported device locale, or null
/// when the table has no answer for it. The result is only used when it
/// is itself supported.
String? familyFallbackCode(Locale locale) {
  final code = normalizeLanguageCode(locale.languageCode);
  final script = _effectiveScript(locale);
  if (script == 'Cyrl') return 'ru';
  if (script == 'Arab') return 'ar';
  if (code == 'sco') return 'en';
  if (script == 'Latn' || script == null) {
    if (_germanicToGerman.contains(code)) return 'de';
    if (_slavicLatinToPolish.contains(code)) return 'pl';
    if (code == 'sr' && script == 'Latn') return 'pl';
  }
  return null;
}

/// Resolves the app language from a saved manual choice and the phone's
/// ordered locales. Pure: every input is a parameter, so the full
/// decision matrix is unit-testable without a device.
DynamicLocaleResolution resolveDynamicLocale({
  required String? savedCode,
  required List<Locale> deviceLocales,
  required List<Locale> supported,
}) {
  final supportedCodes = <String>{
    for (final locale in supported) normalizeLanguageCode(locale.languageCode),
  };

  if (savedCode != null && savedCode.trim().isNotEmpty) {
    final saved = normalizeLanguageCode(savedCode);
    if (supportedCodes.contains(saved)) {
      return DynamicLocaleResolution(
        locale: Locale(saved),
        fromSaved: true,
        matched: true,
      );
    }
  }

  // Pass 1: direct language-code matches across the whole ordered list
  // (the supported set is bare codes, so region/script do not narrow
  // this pass). Walking the full list before any family guess means the
  // user's own later preference beats our earlier inference.
  for (final device in deviceLocales) {
    final code = normalizeLanguageCode(device.languageCode);
    if (supportedCodes.contains(code)) {
      return DynamicLocaleResolution(
        locale: Locale(code),
        fromSaved: false,
        matched: true,
      );
    }
  }

  // Pass 2: the family/script table, again in phone order.
  for (final device in deviceLocales) {
    final fallback = familyFallbackCode(device);
    if (fallback != null && supportedCodes.contains(fallback)) {
      return DynamicLocaleResolution(
        locale: Locale(fallback),
        fromSaved: false,
        matched: true,
      );
    }
  }

  // No match at all: English as a silent technical fallback. The caller
  // shows the first-run picker for this case; nothing here announces a
  // default language to the user.
  final fallback = supportedCodes.contains('en')
      ? const Locale('en')
      : supported.first;
  return DynamicLocaleResolution(
    locale: fallback,
    fromSaved: false,
    matched: false,
  );
}
