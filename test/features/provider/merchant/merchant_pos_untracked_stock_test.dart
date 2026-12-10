import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_pos_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

/// An untracked stock is not a sold-out product.
///
/// `products.stock_quantity` is nullable (000_baseline.sql:131) and the sale
/// RPCs skip a null instead of treating it as zero (000_baseline.sql:3739,
/// :6966). The till prints "-" for such a row
/// (pos/Delwaqty.Pos.Wpf/MainWindow.xaml.cs:342) and sells it with no cap.
/// This page used to collapse the null to 0, which drew the red out-of-stock
/// badge and refused the sale, so one product read green on the till and red
/// in the merchant app.
void main() {
  late AppLocalizations l10n;

  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: [400], materialIcons: true);
    l10n = await AppLocalizations.delegate.load(const Locale('ar'));
  });

  final products = <Map<String, dynamic>>[
    // A known zero: sold out, badge, not tappable.
    {
      'id': 'p-zero',
      'name': 'صنف صفر',
      'price': 10.0,
      'stock_quantity': 0,
      'is_available': true,
      'barcode': '6223000001',
      'image_url': '',
      'category': 'عام',
    },
    // Null: the server did not give a count. Untracked, sells, no badge.
    {
      'id': 'p-null',
      'name': 'صنف بلا رصيد',
      'price': 12.5,
      'stock_quantity': null,
      'is_available': true,
      'barcode': '6223000002',
      'image_url': '',
      'category': 'عام',
    },
    // The key absent entirely: same meaning as null.
    {
      'id': 'p-missing',
      'name': 'صنف بلا حقل',
      'price': 7.0,
      'is_available': true,
      'barcode': '6223000003',
      'image_url': '',
      'category': 'عام',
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

  testWidgets('only a known zero draws the out-of-stock badge', (
    tester,
  ) async {
    usePhone(tester);
    await tester.pumpWidget(buildApp(const MerchantPosPage()));
    await tester.pumpAndSettle();

    // One badge, and it is the zero-stock tile's, not the untracked ones'.
    expect(find.text(l10n.outOfStock), findsOneWidget);
  });

  testWidgets('an untracked stock reads as "-", never as 0', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(buildApp(const MerchantPosPage()));
    await tester.pumpAndSettle();

    // Two untracked tiles, one known-zero tile.
    expect(find.text('${l10n.quantity}: -'), findsNWidgets(2));
    expect(find.text('${l10n.quantity}: 0'), findsOneWidget);
  });

  testWidgets('an untracked product can be put in the cart', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(buildApp(const MerchantPosPage()));
    await tester.pumpAndSettle();

    // A cart line is the only thing that draws this stepper.
    expect(find.byIcon(Icons.add_circle_outline), findsNothing);

    await tester.tap(find.text('صنف بلا رصيد'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.add_circle_outline), findsOneWidget);
  });

  testWidgets('a known-zero product cannot be put in the cart', (
    tester,
  ) async {
    usePhone(tester);
    await tester.pumpWidget(buildApp(const MerchantPosPage()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('صنف صفر'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.add_circle_outline), findsNothing);
  });
}
