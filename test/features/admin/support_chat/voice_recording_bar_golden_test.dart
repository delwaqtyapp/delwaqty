import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/widgets/voice_recording_bar.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

Widget _wrap({required bool dark, required Locale locale, double scale = 1.0}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: VoiceRecordingBar(
              elapsed: Duration(minutes: 1, seconds: 5),
              willCancel: false,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: const [400, 700], materialIcons: true);
  });

  testWidgets('320dp dark RTL', (tester) async {
    setGoldenViewport(tester, size: const Size(320, 160));
    await tester.pumpWidget(_wrap(dark: true, locale: const Locale('ar')));
    // The wave animates forever; capture the deterministic first frame.
    await tester.pump();
    await expectLater(
      find.byType(VoiceRecordingBar),
      matchesGoldenFile('goldens/voice_recording_bar_ar_dark.png'),
    );
  });

  testWidgets('320dp dark RTL at text scale 2 drops arrow and wave', (
    tester,
  ) async {
    setGoldenViewport(tester, size: const Size(320, 160));
    await tester.pumpWidget(
      _wrap(dark: true, locale: const Locale('ar'), scale: 2.0),
    );
    await tester.pump();
    await expectLater(
      find.byType(VoiceRecordingBar),
      matchesGoldenFile('goldens/voice_recording_bar_ar_dark_scale2.png'),
    );
  });

  testWidgets('320dp light LTR', (tester) async {
    setGoldenViewport(tester, size: const Size(320, 160));
    await tester.pumpWidget(_wrap(dark: false, locale: const Locale('en')));
    await tester.pump();
    await expectLater(
      find.byType(VoiceRecordingBar),
      matchesGoldenFile('goldens/voice_recording_bar_en_light.png'),
    );
  });
}
