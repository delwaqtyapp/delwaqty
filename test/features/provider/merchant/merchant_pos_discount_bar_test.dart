import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_pos_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

void main() {
  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: [400], materialIcons: true);
  });

  final products = <Map<String, dynamic>>[
    {
      'id': 'p1',
      'name': 'شاي ليبتون 25 كيس',
      'price': 45.0,
      'stock_quantity': 10,
      'is_available': true,
      'barcode': '6223000111',
      'image_url': '',
      'category': 'مشروبات',
    },
  ];

  Widget buildApp(Widget home) {
    return ProviderScope(
      overrides: [
        providerMerchantIdProvider.overrideWith((_) async => 'm1'),
        merchantProductsProvider.overrideWith((_) async => products),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: ThemeData(fontFamily: 'Cairo'),
        home: home,
      ),
    );
  }

  void usePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets(
    'discount 20 on a 45.00 cart moves the charge bar to 25.00, not 45.00',
    (tester) async {
      usePhone(tester);
      await tester.pumpWidget(buildApp(const MerchantPosPage()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('شاي ليبتون 25 كيس'));
      await tester.pumpAndSettle();

      // Before any discount the bar shows the full subtotal.
      expect(find.text('45.00 ج.م'), findsWidgets);

      // Scroll the discount field into view (cart pane, narrow layout).
      await tester.dragUntilVisible(
        find.widgetWithText(TextField, 'الخصم'),
        find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, -120),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'الخصم'),
        '20',
      );
      await tester.pumpAndSettle();

      // The charge bar is what the cashier collects on: it must show the
      // payable amount (45 - 20 = 25), not the pre-discount subtotal.
      expect(find.text('25.00 ج.م'), findsOneWidget);
    },
  );
}
