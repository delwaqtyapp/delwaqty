// Golden renders of the intro at the settled frame (4.6 s): the genie's
// face and the دلوقتي wordmark inside the ChatGPT scene asset must be
// fully inside the screen at every size (visual defect 2, 2026-12-16).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/shared/widgets/delwa_intro_cinematic.dart';

import '../helpers/golden_harness.dart';

void main() {
  const sizes = <String, Size>{
    '360x800': Size(360, 800),
    '360x640': Size(360, 640),
    '412x915': Size(412, 915),
    '800x1280': Size(800, 1280),
  };

  sizes.forEach((name, size) {
    testWidgets('intro settled frame $name', (tester) async {
      await loadGoldenFonts(cairoWeights: const [400, 600, 700, 800]);
      await drainSystemFontsChange(tester);
      setGoldenViewport(tester, size: size);
      await tester.pumpWidget(
        const MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: Locale('ar'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: DelwaIntroScene(),
          ),
        ),
      );
      // Image codecs resolve on the real event loop; precache so the
      // golden shows the artwork, not a still-decoding placeholder.
      final ctx = tester.element(find.byType(DelwaIntroScene));
      await tester.runAsync(
        () => precacheImage(const AssetImage(IntroAssets.scene), ctx),
      );
      // Advance to the settled frame (4.6 s of the 5.6 s timeline).
      var elapsed = Duration.zero;
      while (elapsed < const Duration(milliseconds: 4600)) {
        await tester.pump(const Duration(milliseconds: 200));
        elapsed += const Duration(milliseconds: 200);
      }
      // Let the resized scene decode finish on the real event loop, then
      // render the same settled frame.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      await tester.pump();
      await expectLater(
        find.byType(DelwaIntroScene),
        matchesGoldenFile('goldens/intro_scene_$name.png'),
      );
    });

    testWidgets('face and wordmark fully on screen $name', (tester) async {
      setGoldenViewport(tester, size: size);
      await tester.pumpWidget(
        const MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: Locale('ar'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: DelwaIntroScene(),
          ),
        ),
      );
      var elapsed = Duration.zero;
      while (elapsed < const Duration(milliseconds: 4600)) {
        await tester.pump(const Duration(milliseconds: 200));
        elapsed += const Duration(milliseconds: 200);
      }
      final sceneImage = find.byWidgetPredicate(
        (w) => w is Image && w.fit == BoxFit.contain,
      );
      expect(sceneImage, findsOneWidget);
      final rect = tester.getRect(sceneImage);
      final screen = Rect.fromLTWH(0, 0, size.width, size.height);
      Rect frac(double l, double t, double r, double b) => Rect.fromLTRB(
        rect.left + rect.width * l,
        rect.top + rect.height * t,
        rect.left + rect.width * r,
        rect.top + rect.height * b,
      );
      final face = frac(
        IntroAssets.faceLeft,
        IntroAssets.faceTop,
        IntroAssets.faceRight,
        IntroAssets.faceBottom,
      );
      final word = frac(
        IntroAssets.wordLeft,
        IntroAssets.wordTop,
        IntroAssets.wordRight,
        IntroAssets.wordBottom,
      );
      expect(screen.contains(face.topLeft), isTrue, reason: 'face $face');
      expect(screen.contains(face.bottomRight), isTrue, reason: 'face $face');
      expect(screen.contains(word.topLeft), isTrue, reason: 'word $word');
      expect(screen.contains(word.bottomRight), isTrue, reason: 'word $word');
      // Taglines sit below the wordmark, never over it.
      final tagline = tester.getRect(
        find.text('كل احتياجاتك... في تطبيق واحد'),
      );
      expect(tagline.top, greaterThanOrEqualTo(word.bottom));
    });
  });
}
