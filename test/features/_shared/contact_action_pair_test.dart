import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/contact_action_pair.dart';

import '../../helpers/golden_harness.dart';

/// The captain's two contact actions are words, and a word that does not fit
/// its box is painted as "اتصال..." - which does not say call, and does not
/// say WhatsApp either. The defect is not overflow: a button that clips
/// reports no exception at all. It is the label being wider than the box it
/// was given, so that is what these tests measure.
///
/// Red on the pre-fix layout (side by side at every size): at 360dp Arabic 2x
/// each label was given 139.1dp for 155.7dp of text.
void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: <int>[400, 500, 600, 700],
      materialIcons: true,
    );
  });

  Widget app(Locale locale, double scale, double width) {
    return MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
      home: Builder(
        builder: (BuildContext ctx) => MediaQuery(
          data: MediaQuery.of(ctx).copyWith(
            size: Size(width, 800),
            textScaler: TextScaler.linear(scale),
          ),
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: const ContactActionPair(onCall: _noop, onWhatsApp: _noop),
            ),
          ),
        ),
      ),
    );
  }

  double naturalWidth(WidgetTester tester, String label, double scale) {
    final Element el = tester.element(find.text(label));
    final TextStyle style = DefaultTextStyle.of(el).style
        .merge(tester.widget<Text>(find.text(label)).style)
        .copyWith(fontFamily: 'Cairo');
    final TextPainter tp = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(el),
      textScaler: TextScaler.linear(scale),
    )..layout();
    return tp.width;
  }

  for (final List<Object> cell in <List<Object>>[
    <Object>[const Locale('ar'), 1.0, 320.0],
    <Object>[const Locale('ar'), 2.0, 360.0],
    <Object>[const Locale('en'), 2.0, 360.0],
    <Object>[const Locale('ar'), 2.0, 320.0],
  ]) {
    final Locale locale = cell[0] as Locale;
    final double scale = cell[1] as double;
    final double width = cell[2] as double;
    testWidgets(
      'contact labels fit their buttons ${locale.languageCode} '
      '${width.toInt()}dp x$scale',
      (WidgetTester tester) async {
        setGoldenViewport(tester, size: Size(width, 800));
        await tester.pumpWidget(app(locale, scale, width));
        await tester.pumpAndSettle();

        final Object? err = tester.takeException();
        expect(err, isNull, reason: 'the pair overflowed: $err');

        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(ContactActionPair)),
        );
        for (final String label in <String>[
          l10n.callCustomer,
          l10n.whatsappCustomer,
        ]) {
          final double natural = naturalWidth(tester, label, scale);
          final double box = tester.getSize(find.text(label)).width;
          debugPrint(
            '[$width x$scale] "$label" box=${box.toStringAsFixed(1)} '
            'natural=${natural.toStringAsFixed(1)}',
          );
          expect(
            box,
            greaterThanOrEqualTo(natural - 0.5),
            reason: '"$label" is painted narrower than the word: '
                '${box.toStringAsFixed(1)}dp for ${natural.toStringAsFixed(1)}dp',
          );
        }

        if (scale > 1.3 || width < 360) {
          final double callTop = tester.getTopLeft(
            find.text(l10n.callCustomer),
          ).dy;
          final double waTop = tester.getTopLeft(
            find.text(l10n.whatsappCustomer),
          ).dy;
          expect(
            waTop,
            greaterThan(callTop + 8),
            reason: 'the two actions share a line, so one of them truncates',
          );
        }
      },
    );
  }
}

void _noop() {}
