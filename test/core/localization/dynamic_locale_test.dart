import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/localization/dynamic_locale.dart';

void main() {
  const supported = <Locale>[
    Locale('ar'),
    Locale('en'),
    Locale('ru'),
    Locale('de'),
    Locale('uk'),
    Locale('it'),
    Locale('pl'),
  ];

  DynamicLocaleResolution resolve({
    String? saved,
    List<Locale> device = const [],
  }) {
    return resolveDynamicLocale(
      savedCode: saved,
      deviceLocales: device,
      supported: supported,
    );
  }

  group('saved manual choice', () {
    test('a supported saved code wins over the phone', () {
      final r = resolve(saved: 'de', device: const [Locale('ar', 'EG')]);
      expect(r.locale, const Locale('de'));
      expect(r.fromSaved, isTrue);
      expect(r.matched, isTrue);
    });

    test('an unsupported saved code is ignored, not rendered', () {
      final r = resolve(saved: 'xx', device: const [Locale('ru', 'RU')]);
      expect(r.locale, const Locale('ru'));
      expect(r.fromSaved, isFalse);
    });

    test('saved codes are normalized (ar_EG -> ar, RU -> ru)', () {
      expect(resolve(saved: 'ar_EG').locale, const Locale('ar'));
      expect(resolve(saved: 'RU').locale, const Locale('ru'));
    });

    test('an empty saved code counts as absent', () {
      final r = resolve(saved: '  ', device: const [Locale('uk', 'UA')]);
      expect(r.locale, const Locale('uk'));
      expect(r.fromSaved, isFalse);
    });
  });

  group('direct device matches', () {
    test('language + region matches by language code', () {
      expect(resolve(device: const [Locale('ru', 'RU')]).locale,
          const Locale('ru'));
      expect(resolve(device: const [Locale('ar', 'EG')]).locale,
          const Locale('ar'));
      expect(resolve(device: const [Locale('de', 'AT')]).locale,
          const Locale('de'));
    });

    test('the first direct match in phone order wins', () {
      final r = resolve(
        device: const [Locale('uk', 'UA'), Locale('ru', 'RU')],
      );
      expect(r.locale, const Locale('uk'));
    });

    test('a later exact preference beats an earlier family guess', () {
      // Bulgarian alone would fall back to Russian; the phone also
      // lists English, and the person's own preference wins.
      final r = resolve(
        device: const [Locale('bg', 'BG'), Locale('en', 'US')],
      );
      expect(r.locale, const Locale('en'));
      expect(r.matched, isTrue);
    });
  });

  group('family/script table', () {
    test('unsupported Cyrillic resolves to Russian', () {
      expect(resolve(device: const [Locale('bg')]).locale,
          const Locale('ru'));
      expect(resolve(device: const [Locale('kk')]).locale,
          const Locale('ru'));
      expect(resolve(device: const [Locale('sr')]).locale,
          const Locale('ru'));
    });

    test('unsupported Arabic-script resolves to Arabic', () {
      expect(resolve(device: const [Locale('fa')]).locale,
          const Locale('ar'));
      expect(resolve(device: const [Locale('ur')]).locale,
          const Locale('ar'));
    });

    test('unsupported Germanic Latin resolves to German', () {
      expect(resolve(device: const [Locale('nl')]).locale,
          const Locale('de'));
      expect(resolve(device: const [Locale('af')]).locale,
          const Locale('de'));
    });

    test('unsupported Slavic Latin resolves to Polish', () {
      expect(resolve(device: const [Locale('cs')]).locale,
          const Locale('pl'));
      expect(
        resolve(
          device: const [
            Locale.fromSubtags(languageCode: 'sr', scriptCode: 'Latn'),
          ],
        ).locale,
        const Locale('pl'),
      );
    });

    test('Scots resolves to English as a match', () {
      final r = resolve(device: const [Locale('sco')]);
      expect(r.locale, const Locale('en'));
      expect(r.matched, isTrue);
    });
  });

  group('no match', () {
    test('an unmatched language is the silent English fallback', () {
      final r = resolve(device: const [Locale('ja', 'JP')]);
      expect(r.locale, const Locale('en'));
      expect(r.matched, isFalse);
      expect(r.fromSaved, isFalse);
    });

    test('Scandinavian languages are not guessed into German', () {
      final r = resolve(device: const [Locale('da', 'DK')]);
      expect(r.locale, const Locale('en'));
      expect(r.matched, isFalse);
    });

    test('legacy codes normalize before matching', () {
      // iw -> he, in -> id: neither is supported, so both fall back.
      expect(resolve(device: const [Locale('iw')]).matched, isFalse);
      expect(resolve(device: const [Locale('in')]).matched, isFalse);
    });

    test('an empty device list falls back unmatched', () {
      final r = resolve();
      expect(r.locale, const Locale('en'));
      expect(r.matched, isFalse);
    });
  });

  group('helpers', () {
    test('normalizeLanguageCode strips region and case', () {
      expect(normalizeLanguageCode('ar_EG'), 'ar');
      expect(normalizeLanguageCode('RU-ru'), 'ru');
      expect(normalizeLanguageCode('iw'), 'he');
    });

    test('isSupportedLanguageCode validates against the supported set', () {
      expect(isSupportedLanguageCode('pl', supported), isTrue);
      expect(isSupportedLanguageCode('PL-pl', supported), isTrue);
      expect(isSupportedLanguageCode('fr', supported), isFalse);
    });

    test('every display-order code has an autonym', () {
      for (final code in kLanguageDisplayOrder) {
        expect(kLanguageAutonyms[code], isNotNull, reason: code);
        expect(isSupportedLanguageCode(code, supported), isTrue,
            reason: code);
      }
    });
  });
}
