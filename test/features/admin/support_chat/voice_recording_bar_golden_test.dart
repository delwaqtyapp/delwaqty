import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/support_chat/presentation/widgets/voice_recording_bar.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

/// Mirrors the real input row: the bar sits in an Expanded, then an 8dp gap
/// and the 40dp mic, inside the row's 12dp horizontal padding. Rendering the
/// bar alone would give it more room than it has in the app and hide hint
/// truncation at 320dp / scale 2.
Widget _wrap({
  required bool dark,
  required Locale locale,
  double scale = 1.0,
  bool willCancel = false,
}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: VoiceRecordingBar(
                    elapsed: const Duration(minutes: 1, seconds: 5),
                    willCancel: willCancel,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: willCancel ? Colors.red : AppColors.chatBrandPurple,
                  ),
                  child: Icon(
                    willCancel
                        ? Icons.delete_outline_rounded
                        : Icons.mic_rounded,
                    color: Colors.white,
                  ),
                ),
              ],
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
    await expectGoldenMatches(
      tester,
      find.byType(VoiceRecordingBar),
      'goldens/voice_recording_bar_ar_dark.png',
    );
  });

  testWidgets('320dp dark RTL at text scale 2 drops arrow, wave and dot', (
    tester,
  ) async {
    setGoldenViewport(tester, size: const Size(320, 160));
    await tester.pumpWidget(
      _wrap(dark: true, locale: const Locale('ar'), scale: 2.0),
    );
    await tester.pump();
    await expectGoldenMatches(
      tester,
      find.byType(VoiceRecordingBar),
      'goldens/voice_recording_bar_ar_dark_scale2.png',
    );
  });

  testWidgets('320dp dark RTL cancel state', (tester) async {
    setGoldenViewport(tester, size: const Size(320, 160));
    await tester.pumpWidget(
      _wrap(dark: true, locale: const Locale('ar'), willCancel: true),
    );
    await tester.pump();
    await expectGoldenMatches(
      tester,
      find.byType(VoiceRecordingBar),
      'goldens/voice_recording_bar_ar_dark_cancel.png',
    );
  });

  testWidgets('320dp light LTR', (tester) async {
    setGoldenViewport(tester, size: const Size(320, 160));
    await tester.pumpWidget(_wrap(dark: false, locale: const Locale('en')));
    await tester.pump();
    await expectGoldenMatches(
      tester,
      find.byType(VoiceRecordingBar),
      'goldens/voice_recording_bar_en_light.png',
    );
  });
}
