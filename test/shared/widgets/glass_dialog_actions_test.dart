import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';

// GlassDialogActions is the button row of every glass dialog. It used to put
// each action in an Expanded, which splits the card evenly however wide the
// label is: at 320dp and text scale 2 "Confirm" painted as "Confi" / "rm" and
// "تأكيد" as "تأكي" / "د", and the AlertDialog it replaced had stacked the
// actions instead. These cases pin the labels to one painted line.
//
// The caveat a reader needs next to these goldens, because it looks like a
// bug in the app and is not one: MaterialIcons is not part of the widget-test
// font set, so the close button in the dialog's top corner renders as a
// hollow square in every golden produced by the widget harness. Text is Cairo
// from assets/fonts and is real.

Future<void> _loadCairo() async {
  final loader = FontLoader('Cairo');
  for (final path in const [
    'assets/fonts/Cairo-300.ttf',
    'assets/fonts/Cairo-400.ttf',
    'assets/fonts/Cairo-500.ttf',
    'assets/fonts/Cairo-600.ttf',
    'assets/fonts/Cairo-700.ttf',
    'assets/fonts/Cairo-800.ttf',
    'assets/fonts/Cairo-900.ttf',
  ]) {
    final bytes = File(path).readAsBytesSync();
    loader.addFont(
      Future.value(ByteData.view(Uint8List.fromList(bytes).buffer)),
    );
  }
  await loader.load();
}

/// Painted lines of [finder]'s paragraph, counted by distinct line tops.
/// `didExceedMaxLines` is false when text WRAPS, so it cannot answer this.
int _paintedLines(WidgetTester tester, Finder finder) {
  final ro = tester.renderObject<RenderParagraph>(finder);
  final text = ro.text.toPlainText();
  final boxes = ro.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: text.length),
  );
  final tops = <double>{};
  for (final b in boxes) {
    tops.add(b.top.roundToDouble());
  }
  return tops.length;
}

void main() {
  setUpAll(_loadCairo);

  // The card's inner width: screen - 2*24 dialog inset - 2*20 card padding.
  final cards = <int, double>{320: 232, 360: 272, 393: 305};

  for (final entry in cards.entries) {
    for (final scale in <double>[1, 2]) {
      for (final lang in <String>['en', 'ar']) {
        testWidgets(
          'glass actions keep each label on one line at ${entry.key}dp x$scale $lang',
          (tester) async {
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.lightTheme(),
                localizationsDelegates:
                    AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                locale: Locale(lang),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: child!,
                ),
                home: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: entry.value,
                      child: Builder(
                        builder: (context) {
                          final l10n = AppLocalizations.of(context);
                          return GlassDialogActions(
                            actions: [
                              TextButton(
                                onPressed: () {},
                                child: Text(l10n.cancel),
                              ),
                              FilledButton(
                                onPressed: () {},
                                child: Text(l10n.confirm),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            final l10n = AppLocalizations.of(
              tester.element(find.byType(GlassDialogActions)),
            );
            expect(
              _paintedLines(tester, find.text(l10n.cancel)),
              1,
              reason: 'cancel label wrapped at ${entry.key}dp x$scale $lang',
            );
            expect(
              _paintedLines(tester, find.text(l10n.confirm)),
              1,
              reason: 'confirm label wrapped at ${entry.key}dp x$scale $lang',
            );
            expect(AppSpacing.d12, greaterThan(0));
          },
        );
      }
    }
  }
}
