import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/ota/min_version_gate.dart';

Widget _app({required int? minimum, required int current}) {
  return ProviderScope(
    child: MaterialApp(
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

  testWidgets('blocks when below the minimum', (tester) async {
    await tester.pumpWidget(_app(minimum: 26, current: 25));
    await tester.pumpAndSettle();
    expect(find.text('لازم تحدّث التطبيق'), findsOneWidget);
    expect(find.text('تحديث الآن'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/min_version_gate.png'),
    );
  });

  testWidgets('fails open when the minimum is unknown', (tester) async {
    await tester.pumpWidget(_app(minimum: null, current: 25));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(find.text('لازم تحدّث التطبيق'), findsNothing);
  });

  testWidgets('does not block at or above the minimum', (tester) async {
    await tester.pumpWidget(_app(minimum: 25, current: 25));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });
}
