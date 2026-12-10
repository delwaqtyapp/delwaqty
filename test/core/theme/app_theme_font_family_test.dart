// The app font has to reach the widgets that take their text style from the
// theme. Chip and AppBar do exactly that: they install the theme's style as the
// DefaultTextStyle their label inherits, replacing the themed style instead of
// merging with it. A style built from a bare AppTextStyles constant carries no
// fontFamily, so those widgets fell back to the platform font while every label
// around them was Cairo - measured on the merchant orders screen at 360dp Arabic
// 1x, where the filter chips and the app bar title came out in the fallback font
// and the cards between them came out in Cairo.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

void main() {
  final themes = <String, ThemeData>{
    'light': AppTheme.lightTheme(),
    'dark': AppTheme.darkTheme(),
  };

  for (final entry in themes.entries) {
    test(
      '${entry.key}: every text style the theme hands out names the app font',
      () {
        final theme = entry.value;
        final styles = <String, TextStyle?>{
          'textTheme.labelLarge': theme.textTheme.labelLarge,
          'textTheme.titleLarge': theme.textTheme.titleLarge,
          'appBarTheme.titleTextStyle': theme.appBarTheme.titleTextStyle,
          'chipTheme.labelStyle': theme.chipTheme.labelStyle,
          'chipTheme.secondaryLabelStyle': theme.chipTheme.secondaryLabelStyle,
          'filledButtonTheme.textStyle': theme
              .filledButtonTheme
              .style
              ?.textStyle
              ?.resolve(<WidgetState>{}),
        };
        for (final style in styles.entries) {
          expect(
            style.value?.fontFamily,
            AppFontFamily.cairo,
            reason: '${style.key} would opt its text out of the app font',
          );
        }
      },
    );
  }

  testWidgets('a FilterChip label renders in the app font', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          body: Center(
            child: FilterChip(
              label: const Text('الكل'),
              selected: true,
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byType(FilterChip),
        matching: find.byType(RichText),
      ),
    );
    expect(paragraph.text.style?.fontFamily, AppFontFamily.cairo);
  });
}
