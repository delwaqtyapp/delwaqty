import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_product_form_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpForm(WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          locale: Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: MerchantProductFormPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('V1-002: a new product defaults its stock to 50', (
    tester,
  ) async {
    await pumpForm(tester);

    // Field order in the form: name, description, price, stock, barcode,
    // category. The stock field is prefilled with the 50 default (the same
    // fallback the stock providers use for a stock-less row).
    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(6));
    final stock = tester.widget<TextFormField>(fields.at(3));
    expect(stock.controller?.text, '50');
    // TextFormField exposes no `decoration` getter: the label is read off
    // the rendered field instead.
    expect(find.text('Stock quantity'), findsOneWidget);
  });

  testWidgets('V1-002: an empty stock blocks saving', (tester) async {
    await pumpForm(tester);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Test product');
    await tester.enterText(fields.at(2), '10');
    await tester.enterText(fields.at(3), '');
    await tester.pump();

    // The save button sits below the 600px test viewport: scroll it into
    // view first or the tap misses and nothing validates.
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pump();

    // Name and price are valid, so the only required-field error is stock.
    expect(find.text('This field is required'), findsOneWidget);
  });
}
