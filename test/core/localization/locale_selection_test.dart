import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/constants/storage_keys.dart';
import 'package:delwaqty/core/localization/admin_locale_provider.dart';
import 'package:delwaqty/core/localization/locale_provider.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(ProviderContainer, SharedPreferencesService)> makeContainer(
    Map<String, Object> initial,
  ) async {
    SharedPreferences.setMockInitialValues(initial);
    final service = SharedPreferencesService(
      await SharedPreferences.getInstance(),
    );
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWith((ref) => service)],
    );
    addTearDown(container.dispose);
    return (container, service);
  }

  test('no saved choice: dynamic, and nothing is written to storage', () async {
    final (container, service) = await makeContainer({});
    final selection = container.read(localeSelectionProvider);
    expect(selection.isManual, isFalse);
    expect(selection.needsFirstRunChoice, isFalse);
    expect(service.getString(key: StorageKeys.locale), isNull);
    expect(container.read(localeProvider), selection.locale);
  });

  test('a saved supported choice is manual and wins', () async {
    final (container, _) = await makeContainer({StorageKeys.locale: 'ru'});
    final selection = container.read(localeSelectionProvider);
    expect(selection.locale, const Locale('ru'));
    expect(selection.isManual, isTrue);
  });

  test('a saved unsupported choice is ignored', () async {
    final (container, _) = await makeContainer({StorageKeys.locale: 'xx'});
    final selection = container.read(localeSelectionProvider);
    expect(selection.isManual, isFalse);
    expect(selection.locale, isNot(const Locale('xx')));
  });

  test(
    'setLocale saves a supported choice and refuses an unsupported one',
    () async {
      final (container, service) = await makeContainer({});
      final notifier = container.read(localeSelectionProvider.notifier);
      await notifier.setLocale(const Locale('de'));
      expect(
        container.read(localeSelectionProvider).locale,
        const Locale('de'),
      );
      expect(container.read(localeSelectionProvider).isManual, isTrue);
      expect(service.getString(key: StorageKeys.locale), 'de');

      await notifier.setLocale(const Locale('xx'));
      expect(
        container.read(localeSelectionProvider).locale,
        const Locale('de'),
      );
      expect(service.getString(key: StorageKeys.locale), 'de');
    },
  );

  test('usePhoneLanguage clears the manual choice', () async {
    final (container, service) = await makeContainer({
      StorageKeys.locale: 'pl',
    });
    final notifier = container.read(localeSelectionProvider.notifier);
    expect(container.read(localeSelectionProvider).isManual, isTrue);
    await notifier.usePhoneLanguage();
    expect(service.getString(key: StorageKeys.locale), isNull);
    expect(container.read(localeSelectionProvider).isManual, isFalse);
  });

  test('admin selection is independent of the app selection', () async {
    final (container, _) = await makeContainer({StorageKeys.adminLocale: 'uk'});
    expect(
      container.read(adminLocaleSelectionProvider).locale,
      const Locale('uk'),
    );
    expect(container.read(adminLocaleSelectionProvider).isManual, isTrue);
    expect(container.read(localeSelectionProvider).isManual, isFalse);
    expect(container.read(adminLocaleProvider), const Locale('uk'));
  });

  testWidgets('a phone-language change is followed live until a manual '
      'pick pins the language', (tester) async {
    addTearDown(() {
      tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    });
    final (container, _) = await makeContainer({});
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            final selection = ref.watch(localeSelectionProvider);
            return MaterialApp(
              locale: selection.locale,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(body: Text(selection.locale.languageCode)),
            );
          },
        ),
      ),
    );
    expect(find.text('en'), findsOneWidget);

    tester.platformDispatcher.localesTestValue = const [Locale('de', 'DE')];
    await tester.pump();
    expect(find.text('de'), findsOneWidget);

    await container
        .read(localeSelectionProvider.notifier)
        .setLocale(const Locale('ru'));
    await tester.pump();
    expect(find.text('ru'), findsOneWidget);

    tester.platformDispatcher.localesTestValue = const [Locale('fr', 'FR')];
    await tester.pump();
    expect(find.text('ru'), findsOneWidget);
  });
}
