import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/delwa_intro_cinematic.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/golden_harness.dart';

void main() {
  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: const [400, 600, 700, 800]);
  });

  final scenarios = <({String name, Size logicalSize, double textScale})>[
    (name: 'mockup frame', logicalSize: const Size(360, 780), textScale: 1),
    (
      name: 'small phone at 2x text',
      logicalSize: const Size(320, 568),
      textScale: 2,
    ),
  ];

  for (final scenario in scenarios) {
    testWidgets('fits ${scenario.name} without overflow', (tester) async {
      const dpr = 3.0;
      setGoldenViewport(
        tester,
        size: Size(
          scenario.logicalSize.width * dpr,
          scenario.logicalSize.height * dpr,
        ),
        devicePixelRatio: dpr,
      );
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          darkTheme: AppTheme.darkTheme(fontFamily: 'Cairo'),
          home: MediaQuery(
            data: MediaQueryData(
              size: scenario.logicalSize,
              devicePixelRatio: dpr,
              textScaler: TextScaler.linear(scenario.textScale),
            ),
            child: const DelwaIntroScene(),
          ),
        ),
      );
      await tester.pump(IntroTimeline.minimumLook);
      expect(find.text('كل احتياجاتك... في تطبيق واحد'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('both themes use the pale lockup on the dark field', (
    tester,
  ) async {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      setGoldenViewport(
        tester,
        size: const Size(1080, 2340),
        devicePixelRatio: 3,
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          darkTheme: AppTheme.darkTheme(fontFamily: 'Cairo'),
          themeMode: mode,
          home: const DelwaIntroScene(),
        ),
      );
      final image = tester.widget<Image>(
        find.byKey(const ValueKey('intro-lockup-image')),
      );
      expect((image.image as AssetImage).assetName, IntroAssets.lockup);
      expect(tester.takeException(), isNull);
    }
  });
}
