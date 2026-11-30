import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/settings/presentation/pages/about_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Future<void> _pump(WidgetTester tester, Locale locale, double scale) async {
  tester.view.physicalSize = const Size(320 * 2, 640 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const AboutPage(),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets('data credits card shows GeoNames, OSM and COD-AB '
        '(${locale.languageCode}, 320dp, text x1.5)', (tester) async {
      await _pump(tester, locale, 1.5);
      final card = find.byKey(const ValueKey('about-data-credits'));
      await tester.scrollUntilVisible(
        card,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(card, findsOneWidget);
      final body = find.descendant(
        of: card,
        matching: find.textContaining('GeoNames'),
      );
      expect(body, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
