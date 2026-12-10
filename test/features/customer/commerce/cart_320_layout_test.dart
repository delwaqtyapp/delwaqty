import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/cart_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The cart on the phone this app is actually sold to: 320dp wide, with the
/// accessibility text scale at 2x - a normal setting in Egypt, not an edge
/// case.
///
/// At that size the summary rows overflowed by 33px in Arabic and 18px in
/// English: `_SummaryRow` put two unbounded [Text]s in a `spaceBetween` row,
/// the leading letters of every label were cut off ("المجموع الفرعي" read
/// "موع الفرعي"), and the item card's line total ran under the + stepper.
/// Overflow throws inside widget tests, so `takeException() == null` proves
/// the rows hold; the geometry assertions prove the labels are whole and the
/// price is not sitting on the stepper, which an ellipsis or a shift would
/// otherwise hide.
class _MockMerchantRepository extends Mock implements MerchantRepository {}

class _FixedCart extends CartNotifier {
  _FixedCart(this.cart);

  final Cart cart;

  @override
  Future<List<Cart>> build() async => [cart];
}

Cart _cart() => Cart(
  id: 'c1',
  merchantId: 'm1',
  merchantName: 'سوبر ماركت النور',
  items: const [
    CartItem(
      id: 'i1',
      productId: 'p1',
      productName: 'زيت عافية ذرة ١.٥ لتر',
      quantity: 2,
      unitPrice: 125.5,
      totalPrice: 251,
    ),
    CartItem(
      id: 'i2',
      productId: 'p2',
      productName: 'أرز مصري',
      quantity: 1,
      unitPrice: 40,
      totalPrice: 40,
    ),
  ],
  subtotal: 291,
  deliveryFee: 15,
  total: 306,
  updatedAt: DateTime(2026, 12, 9),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // The app's own typeface: without it the test font draws every glyph one
    // em wide, which measures a different app.
    final font = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-400.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-700.ttf'));
    await font.load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpCart(WidgetTester tester, String locale) async {
    final merchantRepo = _MockMerchantRepository();
    when(() => merchantRepo.getMerchantById(any()))
        .thenAnswer((_) async => null);

    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cartProvider.overrideWith(() => _FixedCart(_cart())),
          merchantRepositoryProvider.overrideWithValue(merchantRepo),
          multiStoreCartEnabledProvider.overrideWith((ref) async => false),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: Locale(locale),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: const CartPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// A label drawn outside the screen is a clipped label, whatever the reason.
  void expectOnScreen(WidgetTester tester, Finder finder) {
    final Rect rect = tester.getRect(finder);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(320));
  }

  for (final testCase in const [
    ('ar', ['المجموع الفرعي', 'رسوم التوصيل', 'وقت التوصيل', 'الإجمالي']),
    ('en', ['Subtotal', 'Delivery Fee', 'Delivery Time', 'Total']),
  ]) {
    final locale = testCase.$1;
    final labels = testCase.$2;

    testWidgets('cart 320-$locale-2x: no row overflows', (tester) async {
      await pumpCart(tester, locale);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cart 320-$locale-2x: every summary label is whole', (
      tester,
    ) async {
      await pumpCart(tester, locale);
      for (final label in labels) {
        final finder = find.text(label);
        expect(finder, findsOneWidget, reason: '"$label" is not on the page');
        expectOnScreen(tester, finder);
      }
    });

    testWidgets('cart 320-$locale-2x: the line total stays off the stepper', (
      tester,
    ) async {
      await pumpCart(tester, locale);
      final price = find.text(
        '${_money(251)} ${locale == 'ar' ? 'ج.م' : 'EGP'}',
      );
      expect(price, findsOneWidget);
      expectOnScreen(tester, price);
      // The + control is the neighbour the price used to run under.
      final plus = tester.getRect(find.byIcon(Icons.add).first);
      expect(tester.getRect(price).overlaps(plus), isFalse);
    });
  }
}

/// 251 prints as a whole amount: the money format drops the decimals when
/// there are none.
String _money(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(2);
