import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_hierarchy_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';

/// A server-supplied address with both scripts in it, which is the case that
/// reorders around the colon when nothing pins the direction, and the case that
/// the line breaker cuts in the middle of the Arabic name when the box is too
/// narrow.
const _runs = ['ahmed.', 'مصطفى@', 'delwaqty.app'];
const _mixed = 'ahmed.مصطفى@delwaqty.app';

Future<AppLocalizations> _pump(
  WidgetTester tester, {
  required Locale locale,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = const Size(320 * 2, 640 * 2);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  final l10n = await AppLocalizations.delegate.load(locale);
  // The shipped theme, because the shipped theme is what decides the size the
  // address is drawn at and the typeface it is measured in.
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme(),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: AlertDialog(
            title: AdminRoleEmailTitle(label: l10n.adminRole, email: _mixed),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return l10n;
}

void main() {
  // Cairo at the two weights this dialog draws: 400 for the address, 600 for the
  // role label. Without them every glyph is a square of the font size and a
  // width measured here means nothing.
  setUpAll(() => loadGoldenFonts(cairoWeights: [400, 600]));

  testWidgets('the address is set LTR inside an Arabic paragraph', (
    tester,
  ) async {
    await _pump(tester, locale: const Locale('ar'), textScale: 2.0);

    // The dialog's own direction is RTL in Arabic, so a Directionality inside
    // the title that says LTR can only be the one this widget adds.
    final inner = find.descendant(
      of: find.byType(AdminRoleEmailTitle),
      matching: find.byType(Directionality),
    );
    expect(inner, findsOneWidget);
    expect(
      tester.widget<Directionality>(inner).textDirection,
      TextDirection.ltr,
      reason: 'a server-supplied address must not take the ambient direction',
    );
  });

  testWidgets('the address is rendered exactly as the server sent it', (
    tester,
  ) async {
    await _pump(tester, locale: const Locale('ar'));

    // Two runs because the break at the @ is deliberate, but they add up to the
    // server's string: no zero-width spaces, no LRI/PDI. A copy of what is on
    // screen is still a usable address.
    final parts = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(AdminRoleEmailTitle),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data ?? '')
        .join();
    expect(parts, endsWith(_mixed));
    for (final invisible in ['\u200e', '\u2066', '\u200b', '\u00ad']) {
      expect(
        parts.contains(invisible),
        isFalse,
        reason: 'invisible markers would travel with a copy',
      );
    }
  });

  testWidgets('nothing can cut the address short, at any text scale', (
    tester,
  ) async {
    for (final scale in [1.0, 2.0]) {
      await _pump(tester, locale: const Locale('ar'), textScale: scale);
      for (final part in _runs) {
        final text = tester.widget<Text>(find.text(part));
        expect(
          text.maxLines,
          isNull,
          reason: 'a line cap is what turns an address into a different string',
        );
        expect(
          text.overflow,
          isNot(TextOverflow.ellipsis),
          reason: 'at scale $scale an ellipsis hides who is being changed',
        );
      }
    }
  });

  testWidgets('every run of the address fits one line of its box', (
    tester,
  ) async {
    // The keeper's case: the frame that failed was not truncated, it was broken
    // in the middle of مصطفى and of delwaqty. A picture shows that; this says it,
    // and says it in CI. Laid out at the width the widget really gets and at the
    // real text scale, one line has to be enough for each half.
    for (final scale in [1.0, 2.0]) {
      await _pump(tester, locale: const Locale('ar'), textScale: scale);
      for (final part in _runs) {
        final box = tester.renderObject<RenderBox>(find.text(part));
        final style = tester.widget<Text>(find.text(part)).style!;
        final painter = TextPainter(
          text: TextSpan(text: part, style: style),
          textDirection: TextDirection.ltr,
          textScaler: TextScaler.linear(scale),
          maxLines: 1,
        )..layout(maxWidth: box.constraints.maxWidth);
        expect(
          painter.didExceedMaxLines,
          isFalse,
          reason:
              'at text scale $scale "$part" needs more than one line of '
              '${box.constraints.maxWidth}dp, so the breaker has to cut inside '
              'a word - and a cut word is not the name or the domain it was',
        );
        // And it is on one line on screen, not merely able to be.
        final lineHeight = painter.height;
        expect(
          box.size.height,
          lessThanOrEqualTo(lineHeight + 1),
          reason: 'at scale $scale "$part" wrapped on screen',
        );
      }
    }
  });

  testWidgets('the break falls at the @, so the domain is never hidden', (
    tester,
  ) async {
    await _pump(tester, locale: const Locale('ar'), textScale: 2.0);
    final beforeAt = tester.getRect(find.text('مصطفى@'));
    final domain = tester.getRect(find.text('delwaqty.app'));
    expect(
      domain.top,
      greaterThanOrEqualTo(beforeAt.bottom - 1),
      reason: 'the domain belongs on its own line, whole, not cut by a wrap',
    );
  });
}
