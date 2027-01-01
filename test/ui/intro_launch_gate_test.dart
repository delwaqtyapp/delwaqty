import 'package:delwaqty/core/localization/locale_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/delwa_intro_cinematic.dart';
import 'package:delwaqty/shared/widgets/language_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/golden_harness.dart';

void main() {
  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: const [400, 700], materialIcons: true);
  });

  testWidgets('settles at 2.4s and fades only after the first route frame', (
    tester,
  ) async {
    setGoldenViewport(tester);
    final start = tester.binding.clock.now();
    bool firstRouteReported = false;
    Duration? settledAt;
    Duration? fadeStartedAt;
    final readiness = IntroLaunchReadiness(
      onSettled: (_) =>
          settledAt = tester.binding.clock.now().difference(start),
      onFirstRouteFrame: (_) => firstRouteReported = true,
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
        builder: (context, child) => IntroLaunchGate(
          readiness: readiness,
          onFadeStarted: () =>
              fadeStartedAt = tester.binding.clock.now().difference(start),
          child: IntroFirstRouteFrameReporter(
            readiness: readiness,
            child: child!,
          ),
        ),
        home: const Scaffold(body: Center(child: Text('first route'))),
      ),
    );
    expect(firstRouteReported, isTrue);
    expect(settledAt, isNull);
    expect(find.byKey(const ValueKey('intro-overlay')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 2399));
    expect(settledAt, isNull);
    expect(fadeStartedAt, isNull);
    await tester.pump(const Duration(milliseconds: 1));
    expect(settledAt, const Duration(milliseconds: 2400));
    expect(fadeStartedAt, const Duration(milliseconds: 2400));
    expect(find.text('first route'), findsOneWidget);
    await tester.pump(IntroTimeline.crossFade);
    final overlay = find.byKey(const ValueKey('intro-overlay'));
    expect(tester.widget<FadeTransition>(overlay).opacity.value, 0);
    await tester.pump(const Duration(milliseconds: 16));
    expect(overlay, findsNothing);
    readiness.dispose();
  });

  testWidgets('null router child waits for the first routed frame', (
    tester,
  ) async {
    setGoldenViewport(tester);
    final showRoute = ValueNotifier(false);
    addTearDown(showRoute.dispose);
    var capReached = false;
    var fadeStarted = false;
    final readiness = IntroLaunchReadiness(
      onFirstRouteCap: () => capReached = true,
    );
    addTearDown(readiness.dispose);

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
        builder: (context, child) => IntroLaunchGate(
          readiness: readiness,
          onFadeStarted: () => fadeStarted = true,
          child: ValueListenableBuilder<bool>(
            valueListenable: showRoute,
            builder: (context, ready, child) => IntroFirstRouteFrameReporter(
              readiness: readiness,
              child: ready ? child : null,
            ),
            child: const Scaffold(body: Center(child: Text('late route'))),
          ),
        ),
        home: const SizedBox.shrink(),
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    expect(readiness.minimumReached, isTrue);
    expect(capReached, isTrue);
    expect(readiness.firstRouteReady, isFalse);
    expect(fadeStarted, isFalse);
    expect(find.byKey(const ValueKey('intro-overlay')), findsOneWidget);

    showRoute.value = true;
    await tester.pump();
    expect(readiness.firstRouteReady, isTrue);
    expect(fadeStarted, isTrue);
    expect(find.text('late route'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(IntroTimeline.crossFade);
    final overlay = find.byKey(const ValueKey('intro-overlay'));
    expect(tester.widget<FadeTransition>(overlay).opacity.value, 0);
    await tester.pump(const Duration(milliseconds: 16));
    expect(overlay, findsNothing);
  });

  testWidgets('launch overlay absorbs login taps at 1s', (tester) async {
    setGoldenViewport(tester);
    final readiness = IntroLaunchReadiness();
    addTearDown(readiness.dispose);
    var loginPressed = false;

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => IntroLaunchGate(
          readiness: readiness,
          child: IntroFirstRouteFrameReporter(
            readiness: readiness,
            child: child,
          ),
        ),
        home: Scaffold(
          body: Center(
            child: TextButton(
              key: const ValueKey('covered-login-action'),
              onPressed: () => loginPressed = true,
              child: const Text('Continue'),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    expect(find.byKey(const ValueKey('intro-overlay')), findsOneWidget);
    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('covered-login-action'))),
    );
    await tester.pump();
    expect(loginPressed, isFalse);
  });

  testWidgets('launch overlay absorbs first-run language taps at 1s', (
    tester,
  ) async {
    setGoldenViewport(tester);
    final readiness = IntroLaunchReadiness();
    addTearDown(readiness.dispose);
    String? chosenLanguage;
    var phoneLanguageChosen = false;
    var underlyingRoutePressed = false;

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => IntroLaunchGate(
          readiness: readiness,
          child: FirstRunLanguageGate(
            selection: const LocaleSelection(
              locale: Locale('en'),
              isManual: false,
              needsFirstRunChoice: true,
            ),
            onPickLanguage: (code) async {
              chosenLanguage = code;
            },
            onPickPhone: () async {
              phoneLanguageChosen = true;
            },
            child: IntroFirstRouteFrameReporter(
              readiness: readiness,
              child: child,
            ),
          ),
        ),
        home: Scaffold(
          body: Center(
            child: TextButton(
              key: const ValueKey('covered-first-run-route-action'),
              onPressed: () => underlyingRoutePressed = true,
              child: const Text('Continue'),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    final englishRow = find.byKey(const ValueKey('language-picker-en'));
    expect(find.byType(FirstRunLanguageGate), findsOneWidget);
    expect(englishRow, findsOneWidget);
    expect(find.byKey(const ValueKey('intro-overlay')), findsOneWidget);
    await tester.tapAt(tester.getCenter(englishRow));
    await tester.pump();

    expect(chosenLanguage, isNull);
    expect(phoneLanguageChosen, isFalse);
    expect(underlyingRoutePressed, isFalse);
  });
}
