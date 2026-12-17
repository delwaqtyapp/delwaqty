import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/localization/locale_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/language_picker.dart';

void main() {
  Future<void> pumpPicker(
    WidgetTester tester, {
    required LocaleSelection selection,
    required List<String> picks,
    required List<bool> phonePicks,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: LanguagePickerList(
            selection: selection,
            onPickLanguage: picks.add,
            onPickPhone: () => phonePicks.add(true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('every language is named in itself, phone row first', (
    tester,
  ) async {
    final picks = <String>[];
    final phonePicks = <bool>[];
    await pumpPicker(
      tester,
      selection: const LocaleSelection(
        locale: Locale('de'),
        isManual: true,
        needsFirstRunChoice: false,
      ),
      picks: picks,
      phonePicks: phonePicks,
    );
    expect(find.text('Phone language'), findsOneWidget);
    for (final name in [
      'العربية',
      'English',
      'Русский',
      'Deutsch',
      'Українська',
      'Italiano',
      'Polski',
    ]) {
      expect(find.text(name), findsWidgets, reason: name);
    }
    // Exactly one check: the manual language in effect.
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('language-picker-ru')));
    expect(picks, ['ru']);

    await tester.tap(find.byKey(const ValueKey('language-picker-phone')));
    expect(phonePicks, [true]);
  });

  testWidgets('while dynamic, the check sits on the phone row', (tester) async {
    await pumpPicker(
      tester,
      selection: const LocaleSelection(
        locale: Locale('en'),
        isManual: false,
        needsFirstRunChoice: false,
      ),
      picks: <String>[],
      phonePicks: <bool>[],
    );
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    final phoneRow = find.byKey(const ValueKey('language-picker-phone'));
    expect(
      find.descendant(
        of: phoneRow,
        matching: find.byIcon(Icons.check_circle_rounded),
      ),
      findsOneWidget,
    );
  });

  testWidgets('first-run gate asks only when the phone matched nothing', (
    tester,
  ) async {
    Future<void> pumpGate(bool needsChoice) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: FirstRunLanguageGate(
            selection: LocaleSelection(
              locale: const Locale('en'),
              isManual: false,
              needsFirstRunChoice: needsChoice,
            ),
            onPickLanguage: (_) async {},
            onPickPhone: () async {},
            child: const Scaffold(body: Text('app-child')),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpGate(true);
    expect(find.text('Choose your language'), findsOneWidget);
    expect(find.byType(LanguagePickerList), findsOneWidget);

    await pumpGate(false);
    expect(find.text('Choose your language'), findsNothing);
    expect(find.text('app-child'), findsOneWidget);
  });

  testWidgets('the sheet reports the pick and closes', (tester) async {
    final picks = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showLanguagePickerSheet(
                context,
                selection: const LocaleSelection(
                  locale: Locale('en'),
                  isManual: false,
                  needsFirstRunChoice: false,
                ),
                onPickLanguage: (code) async => picks.add(code),
                onPickPhone: () async {},
              ),
              child: const Text('open-picker'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open-picker'));
    await tester.pumpAndSettle();
    expect(find.byType(LanguagePickerList), findsOneWidget);
    // The sheet viewport builds rows lazily; scroll the target row in.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('language-picker-it')),
      100,
    );
    await tester.tap(find.byKey(const ValueKey('language-picker-it')));
    await tester.pumpAndSettle();
    expect(picks, ['it']);
    expect(find.byType(LanguagePickerList), findsNothing);
  });
}
