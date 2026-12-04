import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/ota/min_version_gate.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/services/ota/ota_update_dialog.dart';
import 'package:delwaqty/services/ota/ota_update_manager.dart';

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
      // Decode the genie before the golden so the capture never races it.
      await tester.runAsync(() async {
        await precacheImage(
          AssetImage(GenieArt.pathOf(GenieKind.box)),
          tester.element(find.byType(MinVersionGate)),
        );
      });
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
            GlobalCupertinoLocalizations.delegate,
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

  testWidgets('Update now opens the update dialog above the blocking screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en'), Locale('ar')],
          builder: (context, child) => MinVersionGate(
            loadMinimum: () async => 26,
            loadCurrent: () async => 25,
            checkUpdate: (_) async => const OtaCheckResult(
              current: 25,
              latest: 26,
              needsUpdate: true,
            ),
            updateActions: OtaUpdateActions(
              download: (_) async => const OtaDownloadResult(),
              canInstall: () async => true,
              install: (_) async => null,
            ),
            child: child,
          ),
          home: const Scaffold(body: Center(child: Text('home'))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(minVersionBlocked.value, isTrue);
    await tester.tap(find.widgetWithText(FilledButton, 'تحديث الآن'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(OtaUpdateDialog), findsOneWidget);
    expect(find.byType(OtaUpdateDialog).hitTestable(), findsOneWidget);
  });

  testWidgets('the blocking screen scrolls at 320dp and text scale 2', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 480),
          textScaler: TextScaler.linear(2),
        ),
        child: _app(minimum: 26, current: 25),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(SingleChildScrollView), findsOneWidget);
  });

  testWidgets('the app auto prompt stays quiet while blocked', (tester) async {
    minVersionBlocked.value = true;
    addTearDown(() => minVersionBlocked.value = false);
    final shown = await showOtaUpdateIfAvailable(
      flavor: AppFlavor.customer,
      check: (_) async =>
          const OtaCheckResult(current: 1, latest: 2, needsUpdate: true),
    );
    expect(shown, isFalse);
  });

  testWidgets('shows the not-ready text when no newer build is published', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en'), Locale('ar')],
          builder: (context, child) => MinVersionGate(
            loadMinimum: () async => 26,
            loadCurrent: () async => 25,
            checkUpdate: (_) async => const OtaCheckResult(
              current: 25,
              latest: 25,
              needsUpdate: false,
            ),
            child: child,
          ),
          home: const Scaffold(body: Center(child: Text('home'))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('مفيش نسخة جديدة جاهزة لسه. جرّب كمان شوية.'),
      findsNothing,
    );
    expect(
      find.text(
        'النسخة اللي معاك قديمة ومش هتشتغل معانا كويس. حدّث دلوقتي وكمّل.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'تحديث الآن'));
    await tester.pumpAndSettle();
    expect(
      find.text('مفيش نسخة جديدة جاهزة لسه. جرّب كمان شوية.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'النسخة اللي معاك قديمة ومش هتشتغل معانا كويس. حدّث دلوقتي وكمّل.',
      ),
      findsNothing,
    );
    expect(find.widgetWithText(FilledButton, 'تحديث الآن'), findsOneWidget);
  });
}
