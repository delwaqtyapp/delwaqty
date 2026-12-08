import 'package:delwaqty/features/driver/presentation/widgets/offer_fare_hero.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';

// The hero fare is the figure a captain decides on, so it is measured rather
// than eyeballed: the unit may move to its own line when the line is full, and
// the amount may not shrink, wrap or truncate to make room for it.

void main() {
  setUpAll(() async => loadGoldenFonts());

  Future<void> pumpHero(
    WidgetTester tester, {
    double scale = 2,
    double width = 320,
  }) async {
    setGoldenViewport(tester, size: Size(width, 400));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: ThemeData(fontFamily: 'Cairo'),
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 400),
            textScaler: TextScaler.linear(scale),
          ),
          child: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(12),
              child: OfferFareHero(amount: 1250.5, currency: 'EGP'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  RenderParagraph paragraphOf(WidgetTester tester, String text) =>
      tester.renderObject<RenderParagraph>(find.text(text));

  testWidgets('at 2x on 320dp the unit is one word on one line', (
    tester,
  ) async {
    final AppLocalizations ar = lookupAppLocalizations(const Locale('ar'));
    await pumpHero(tester);
    final RenderParagraph unit = paragraphOf(tester, ar.currencySymbol);
    final double oneLineHeight = unit.getMinIntrinsicHeight(double.infinity);
    expect(
      unit.size.height,
      lessThan(oneLineHeight * 1.5),
      reason:
          'the unit wrapped inside itself: an Arabic word broken across lines '
          'reads as damage, so it must drop whole or stay beside the amount',
    );
  });

  testWidgets('the amount is not squeezed, wrapped or truncated', (
    tester,
  ) async {
    await pumpHero(tester);
    final RenderParagraph amount = paragraphOf(tester, '1250.50');
    expect(amount.didExceedMaxLines, isFalse);
    expect(
      amount.size.width,
      closeTo(amount.getMaxIntrinsicWidth(double.infinity), 1),
      reason: 'the figure must render at its own width, never compressed',
    );
    final double oneLineHeight = amount.getMinIntrinsicHeight(double.infinity);
    expect(amount.size.height, lessThan(oneLineHeight * 1.5));
  });

  testWidgets('at 1x the unit sits beside the amount, not under it', (
    tester,
  ) async {
    final AppLocalizations ar = lookupAppLocalizations(const Locale('ar'));
    await pumpHero(tester, scale: 1);
    final Rect amount = tester.getRect(find.text('1250.50'));
    final Rect unit = tester.getRect(find.text(ar.currencySymbol));
    expect(
      (amount.bottom - unit.bottom).abs(),
      lessThan(8),
      reason: 'at normal text size the unit belongs on the amount line',
    );
  });
}
