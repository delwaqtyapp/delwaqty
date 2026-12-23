import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/delwa_intro_cinematic.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/golden_harness.dart';

void main() {
  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: const [400, 700]);
  });

  Future<void> pumpScene(WidgetTester tester) async {
    setGoldenViewport(
      tester,
      size: const Size(1080, 2340),
      devicePixelRatio: 3,
    );
    await tester.pumpWidget(
      const MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: DelwaIntroScene(),
      ),
    );
  }

  testWidgets('settled art uses no blur, shader, custom painter or shadow', (
    tester,
  ) async {
    await pumpScene(tester);
    await tester.pump(IntroTimeline.minimumLook);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.byType(ShaderMask), findsNothing);
    expect(find.byType(CustomPaint), findsNothing);
    expect(find.byType(PhysicalModel), findsNothing);
    expect(find.byType(PhysicalShape), findsNothing);
    expect(find.byType(Transform), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the only repeat starts the skyline breath after 6 seconds', (
    tester,
  ) async {
    await pumpScene(tester);
    await tester.pump(const Duration(milliseconds: 5900));
    var opacity = tester.widget<Opacity>(
      find.byKey(const ValueKey('intro-skyline-opacity')),
    );
    expect(opacity.opacity, 1);

    await tester.pump(const Duration(milliseconds: 100));
    opacity = tester.widget<Opacity>(
      find.byKey(const ValueKey('intro-skyline-opacity')),
    );
    expect(opacity.opacity, closeTo(0.85, 0.01));

    await tester.pump(IntroTimeline.skylineBreathHalfCycle);
    opacity = tester.widget<Opacity>(
      find.byKey(const ValueKey('intro-skyline-opacity')),
    );
    expect(opacity.opacity, closeTo(1, 0.01));
    expect(tester.takeException(), isNull);
  });
}
