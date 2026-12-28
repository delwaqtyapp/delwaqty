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

  Future<void> pumpSettled(
    WidgetTester tester, {
    required Size logicalSize,
    required double textScale,
    required String theme,
  }) async {
    final dpr = tester.view.devicePixelRatio;
    setGoldenViewport(
      tester,
      size: Size(logicalSize.width * dpr, logicalSize.height * dpr),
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
        themeMode: theme == 'dark' ? ThemeMode.dark : ThemeMode.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const DelwaIntroScene(),
      ),
    );
    final context = tester.element(find.byType(DelwaIntroScene));
    expect(MediaQuery.sizeOf(context), logicalSize);
    await drainSystemFontsChange(tester);
    await tester.runAsync(() async {
      await precacheImage(const AssetImage(IntroAssets.skyline), context);
      await precacheImage(const AssetImage(IntroAssets.lockup), context);
    });
    await tester.pump(IntroTimeline.minimumLook);
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  testWidgets('settled splash at the 360x780 mockup frame', (tester) async {
    tester.view.devicePixelRatio = 3;
    await pumpSettled(
      tester,
      logicalSize: const Size(360, 780),
      textScale: 1,
      theme: 'light',
    );

    final lockup = tester.getRect(
      find.byKey(const ValueKey('intro-lockup-image')),
    );
    final skyline = tester.getRect(
      find.byKey(const ValueKey('intro-skyline-image')),
    );
    final taglineRect = tester.getRect(
      find.byKey(const ValueKey('intro-tagline-text')),
    );
    final rule = tester.getRect(find.byKey(const ValueKey('intro-gold-rule')));
    final tagline = find.text('كل احتياجاتك... في تطبيق واحد');
    expect(tagline, findsOneWidget);
    expect(lockup.top, closeTo(780 * 0.185, 0.1));
    expect(lockup.width, closeTo(360 * 0.703, 0.1));
    expect(skyline.width, 360);
    expect(skyline.bottom, closeTo(780 * 0.79, 0.1));
    expect(rule.top, closeTo(780 * 0.625, 0.5));
    expect(rule.top - taglineRect.bottom, greaterThanOrEqualTo(11));
    expect(tester.takeException(), isNull);
    await expectGoldenMatches(
      tester,
      find.byType(DelwaIntroScene),
      'goldens/splash_settled_360x780.png',
    );
  });

  testWidgets('320x568 at 2x text keeps the tagline clear of the skyline', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    await pumpSettled(
      tester,
      logicalSize: const Size(320, 568),
      textScale: 2,
      theme: 'dark',
    );

    final lockup = tester.getRect(
      find.byKey(const ValueKey('intro-lockup-image')),
    );
    final skyline = tester.getRect(
      find.byKey(const ValueKey('intro-skyline-image')),
    );
    final taglineRect = tester.getRect(
      find.byKey(const ValueKey('intro-tagline-text')),
    );
    final rule = tester.getRect(find.byKey(const ValueKey('intro-gold-rule')));
    expect(find.text('كل احتياجاتك... في تطبيق واحد'), findsOneWidget);
    expect(lockup.width, lessThan(320 * 0.703));
    expect(lockup.bottom, lessThan(568 * 0.593));
    expect(taglineRect.left, greaterThanOrEqualTo(20));
    expect(taglineRect.right, lessThanOrEqualTo(300));
    expect(rule.top - taglineRect.bottom, greaterThanOrEqualTo(11));
    expect(skyline.top, greaterThan(568 * 0.625));
    expect(rule.bottom, lessThan(skyline.top));
    expect(tester.takeException(), isNull);
    await expectGoldenMatches(
      tester,
      find.byType(DelwaIntroScene),
      'goldens/splash_settled_320x568_text2.png',
    );
  });

  testWidgets('320x568 tagline at 3x text stays on one line', (tester) async {
    tester.view.devicePixelRatio = 3;
    await pumpSettled(
      tester,
      logicalSize: const Size(320, 568),
      textScale: 3,
      theme: 'dark',
    );

    final taglineRect = tester.getRect(
      find.byKey(const ValueKey('intro-tagline-text')),
    );
    final rule = tester.getRect(find.byKey(const ValueKey('intro-gold-rule')));
    expect(taglineRect.left, greaterThanOrEqualTo(20));
    expect(taglineRect.right, lessThanOrEqualTo(300));
    expect(rule.top - taglineRect.bottom, greaterThanOrEqualTo(11));
    expect(tester.takeException(), isNull);
  });
}
