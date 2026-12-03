import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/ota/min_version_gate.dart';

import '../../helpers/golden_harness.dart';

Widget _app({required int? minimum, required int current, bool dark = false}) {
  return ProviderScope(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: dark
          ? AppTheme.darkTheme(fontFamily: 'Cairo')
          : AppTheme.lightTheme(fontFamily: 'Cairo'),
      locale: const Locale('ar'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: MinVersionGate(
        loadMinimum: () async => minimum,
        loadCurrent: () async => current,
        child: const Scaffold(body: Center(child: Text('home'))),
      ),
    ),
  );
}

void main() {
  test('isBelowMinAppVersion', () {
    expect(isBelowMinAppVersion(current: 24, minimum: 25), isTrue);
    expect(isBelowMinAppVersion(current: 25, minimum: 25), isFalse);
    expect(isBelowMinAppVersion(current: 1, minimum: null), isFalse);
    expect(isBelowMinAppVersion(current: 1, minimum: 0), isFalse);
  });

  for (final dark in [false, true]) {
    testWidgets('blocks when below the minimum (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      await loadGoldenFonts(materialIcons: true);
      setGoldenViewport(tester, size: const Size(390, 844));
      await tester.pumpWidget(_app(minimum: 26, current: 25, dark: dark));
      await tester.pumpAndSettle();
      expect(find.text('لازم تحدّث التطبيق'), findsOneWidget);
      expect(find.text('تحديث الآن'), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          'goldens/min_version_gate_${dark ? 'dark' : 'light'}.png',
        ),
      );
    });
  }

  testWidgets('fails open when the minimum is unknown', (tester) async {
    await tester.pumpWidget(_app(minimum: null, current: 25));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(find.text('لازم تحدّث التطبيق'), findsNothing);
  });

  testWidgets('fails open when the config loader throws', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en'), Locale('ar')],
          home: MinVersionGate(
            loadMinimum: () async => throw Exception('offline'),
            loadCurrent: () async => 25,
            child: const Scaffold(body: Text('home')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('does not block at or above the minimum', (tester) async {
    await tester.pumpWidget(_app(minimum: 25, current: 25));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });
}
