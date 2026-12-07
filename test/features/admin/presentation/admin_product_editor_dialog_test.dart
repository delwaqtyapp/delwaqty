import 'package:delwaqty/features/admin/presentation/widgets/admin_product_editor_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A product whose stock_quantity is NULL is not tracked. This is the case the
/// bug hit: the dialog pre-filled 0, so a rename saved 0 over NULL and started
/// tracking the product at zero.
const _untracked = <String, dynamic>{
  'id': 'p1',
  'name': 'Rice',
  'price': 25.0,
  'compare_at_price': null,
  'category': 'grocery',
  'image_url': '',
  'description': '',
  'is_available': true,
  'stock_quantity': null,
};

const _tracked = <String, dynamic>{
  'id': 'p2',
  'name': 'Rice',
  'price': 25.0,
  'compare_at_price': null,
  'category': 'grocery',
  'image_url': '',
  'description': '',
  'is_available': true,
  'stock_quantity': 12,
};

/// A legacy integer the current rule would refuse if it were typed: ten digits,
/// which the old integer column could hold. It must not block a rename, because
/// the admin never touches it and nothing about stock is sent.
const _legacyHuge = <String, dynamic>{
  'id': 'p3',
  'name': 'Rice',
  'price': 25.0,
  'compare_at_price': null,
  'category': 'grocery',
  'image_url': '',
  'description': '',
  'is_available': true,
  'stock_quantity': 1000000000,
};

/// Opens the dialog over a host page and returns the payload it pops with.
Future<Map<String, dynamic>?> _openAndSave(
  WidgetTester tester,
  Map<String, dynamic> product, {
  String? typeIntoStock,
}) async {
  Map<String, dynamic>? popped;
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                popped = await showDialog<Map<String, dynamic>>(
                  context: context,
                  builder: (_) => AdminProductEditorDialog(
                    product: product,
                    merchantId: 'm1',
                    l10n: AppLocalizations.of(context),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );

  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();

  final stockField = find.widgetWithText(TextField, 'Stock quantity');
  expect(stockField, findsOneWidget);

  if (typeIntoStock != null) {
    await tester.enterText(stockField, typeIntoStock);
    await tester.pump();
  }

  await tester.tap(find.text('Save Product'));
  await tester.pumpAndSettle();
  return popped;
}

String _stockText(WidgetTester tester) {
  final field = tester.widget<TextField>(
    find.widgetWithText(TextField, 'Stock quantity'),
  );
  return field.controller!.text;
}

void main() {
  testWidgets('an untracked product opens with an empty stock field', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: AdminProductEditorDialog(
                product: _untracked,
                merchantId: 'm1',
                l10n: AppLocalizations.of(context),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      _stockText(tester),
      isEmpty,
      reason: 'NULL stock must not read as 0',
    );
    // The helper states the unit the column stores, so the admin knows the rule
    // before they break it rather than after.
    expect(find.text('Whole units'), findsOneWidget);
  });

  testWidgets('renaming an untracked product sends no stock at all', (
    tester,
  ) async {
    final popped = await _openAndSave(tester, _untracked);
    expect(popped, isNotNull);
    expect(
      popped!.containsKey('stock_quantity'),
      isFalse,
      reason: 'the rename must not carry a stock value it was never given',
    );
  });

  testWidgets('renaming a tracked product leaves its stock untouched', (
    tester,
  ) async {
    Map<String, dynamic>? captured;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  captured = await showDialog<Map<String, dynamic>>(
                    context: context,
                    builder: (_) => AdminProductEditorDialog(
                      product: _tracked,
                      merchantId: 'm1',
                      l10n: AppLocalizations.of(context),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(_stockText(tester), '12');

    await tester.tap(find.text('Save Product'));
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(
      captured!.containsKey('stock_quantity'),
      isFalse,
      reason: 'an untouched field must not rewrite the stock',
    );
  });

  testWidgets('typing a stock value sends that value', (tester) async {
    final popped = await _openAndSave(tester, _tracked, typeIntoStock: '7');
    expect(popped!['stock_quantity'], 7);
  });

  testWidgets('starting to track an untracked product sends the number typed', (
    tester,
  ) async {
    final popped = await _openAndSave(tester, _untracked, typeIntoStock: '3');
    expect(popped!['stock_quantity'], 3);
  });
  testWidgets('a whole stock is sent as an integer', (tester) async {
    final popped = await _openAndSave(tester, _tracked, typeIntoStock: '7');
    expect(popped!['stock_quantity'], 7);
    expect(popped['stock_quantity'], isA<int>());
  });

  testWidgets('unusable stock is refused, and the dialog stays open', (
    tester,
  ) async {
    Map<String, dynamic>? captured;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  captured = await showDialog<Map<String, dynamic>>(
                    context: context,
                    builder: (_) => AdminProductEditorDialog(
                      product: _tracked,
                      merchantId: 'm1',
                      l10n: AppLocalizations.of(context),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Stock quantity'),
      '2.5',
    );
    await tester.tap(find.text('Save Product'));
    await tester.pumpAndSettle();

    expect(
      captured,
      isNull,
      reason: 'a refused save must not close the dialog',
    );
    expect(find.text('Save Product'), findsOneWidget);
    expect(find.text('Whole units only'), findsOneWidget);

    // Typing clears the message rather than leaving it up.
    await tester.enterText(
      find.widgetWithText(TextField, 'Stock quantity'),
      '2',
    );
    await tester.pumpAndSettle();
    expect(find.text('Whole units only'), findsNothing);
  });
  testWidgets('a legacy stock the rule would refuse does not block a rename', (
    tester,
  ) async {
    final popped = await _openAndSave(tester, _legacyHuge);
    expect(popped, isNotNull, reason: 'the rename must be able to save');
    expect(popped!.containsKey('stock_quantity'), isFalse);
  });
}
