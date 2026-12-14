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

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.dragUntilVisible(
      finder,
      find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
      const Offset(0, -120),
    );
    await tester.pumpAndSettle();
  }

  Future<void> typeStaleInvalidTendered(WidgetTester tester) async {
    await tester.pumpWidget(buildApp(const MerchantPosPage()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('شاي ليبتون 25 كيس'));
    await tester.pumpAndSettle();

    // Type an amount the parser refuses ('12,345' is the ambiguous shape)
    // into the cash-received field while cash is selected.
    await scrollTo(
      tester,
      find.widgetWithText(TextField, 'المبلغ المستلم (كاش)'),
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'المبلغ المستلم (كاش)'),
      '12,345',
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a cash sale with an invalid tendered amount is still refused', (
    tester,
  ) async {
    usePhone(tester);
    await typeStaleInvalidTendered(tester);

    await tester.tap(find.text('تحصيل'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining('أدخل مبلغًا صالحًا'), findsOneWidget);
  });

  testWidgets(
    'an instapay sale is not blocked by a stale invalid tendered amount',
    (tester) async {
      usePhone(tester);
      await typeStaleInvalidTendered(tester);

      // Switch to instapay: the cash-received field leaves the screen, so
      // its stale invalid text must not block the sale with a message
      // pointing at a field that is no longer visible (HOLD on #1932).
      // The dropdown sits above the tendered field the helper scrolled
      // to, outside the cart viewport, where a plain finder cannot see
      // it (ensureVisible threw 'No element' on CI): scroll the cart
      // list back up until it is built and visible, the way the
      // barcode test reaches it, then align it fully in view.
      await tester.dragUntilVisible(
        find.byType(DropdownButtonFormField<String>),
        find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, 120),
      );
      await Scrollable.ensureVisible(
        tester.element(find.byType(DropdownButtonFormField<String>)),
        alignment: 0.25,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إنستا باي').last);
      await tester.pumpAndSettle();

      expect(
        find.widgetWithText(TextField, 'المبلغ المستلم (كاش)'),
        findsNothing,
      );

      await scrollTo(
        tester,
        find.widgetWithText(TextField, 'رقم العملية (التحويل)'),
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'رقم العملية (التحويل)'),
        '123456',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('تحصيل'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      // The sale proceeds past the amount guard to the RPC, which cannot
      // run in this test (Supabase is not initialized) and surfaces as a
      // sale failure — never as the invalid-amount refusal.
      expect(find.textContaining('أدخل مبلغًا صالحًا'), findsNothing);
      expect(find.textContaining('فشل البيع'), findsOneWidget);
    },
  );
}
