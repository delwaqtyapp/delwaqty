import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/cart_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The cart's app bar and its per-store subtotal row, at 320dp with the 2x
/// text scale.
///
/// Two defects, one class. The app bar drew the title and a "تفريغ السلة" /
/// "Clear Cart" label side by side: at 320dp 2x the label took the whole
/// trailing slot and the title was laid out with no width left, so the screen
/// drew with no title at all in either language. And `_StoreSubtotalRow` was
/// the same unbounded `spaceBetween` pair the main summary rows had, so a
/// store with a long name pushed its amount off the edge.
///
/// A test that only asked "is there a Text whose data is the title" passes on
/// the broken bar: the Text was there and simply had no room to draw. So these
/// assertions are geometry, taken from the paragraph the bar actually paints.
class _MockMerchantRepository extends Mock implements MerchantRepository {}

class _FixedCart extends CartNotifier {
  _FixedCart(this.carts);

  final List<Cart> carts;

  @override
  Future<List<Cart>> build() async => carts;
}

Cart _store(String id, String name, double subtotal) => Cart(
  id: id,
  merchantId: 'm-$id',
  merchantName: name,
  items: [
    CartItem(
      id: 'i-$id',
      productId: 'p-$id',
      productName: 'زيت عافية ذرة ١.٥ لتر',
      quantity: 2,
      unitPrice: 125.5,
      totalPrice: subtotal,
    ),
  ],
  subtotal: subtotal,
  deliveryFee: 15,
  total: subtotal + 15,
  updatedAt: DateTime(2026, 12, 9),
);

/// The app's theme with the bar's title pinned to Cairo. The real bar draws
/// the title in the phone's system face; Cairo is the closest stand-in a
/// widget test has for a real face, and the fallback below stays in step
/// because `_ClearCartAction` measures the title through this same style.
ThemeData _theme() {
  final ThemeData base = AppTheme.lightTheme(fontFamily: 'Cairo');
  return base.copyWith(
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
        fontFamily: 'Cairo',
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // The app's own typeface. The app bar's title style carries no family, so
    // on a phone it draws in the system face; the widget test's default face
    // is a 1-em-per-glyph box font that no Arabic string fits in, which would
    // measure a bar nobody ships. `_theme` below pins the bar's title to Cairo
    // so the measurement and the paint are the same face.
    final cairo = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-400.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-600.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-700.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-800.ttf'));
    await cairo.load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpCart(
    WidgetTester tester, {
    required String locale,
    required double width,
    required double textScale,
    List<Cart>? carts,
  }) async {
    final merchantRepo = _MockMerchantRepository();
    when(() => merchantRepo.getMerchantById(any()))
        .thenAnswer((_) async => null);

    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cartProvider.overrideWith(
            () => _FixedCart(carts ?? [_store('a', 'سوبر ماركت النور', 291)]),
          ),
          merchantRepositoryProvider.overrideWithValue(merchantRepo),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: Locale(locale),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: _theme(),
          home: const CartPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// The paragraph the bar paints for [text], and the width the string needs
  /// on one line in that same paragraph's own face.
  (RenderParagraph, double) paragraph(WidgetTester tester, String text) {
    final RenderParagraph render = tester.renderObject<RenderParagraph>(
      find.text(text),
    );
    return (render, render.getMaxIntrinsicWidth(double.infinity));
  }

  void expectInsideScreen(Rect rect, double width) {
    expect(rect.left, greaterThanOrEqualTo(-0.5));
    expect(rect.right, lessThanOrEqualTo(width + 0.5));
  }

  testWidgets('cart app bar 320-en-2x: the title is whole and on one line', (
    tester,
  ) async {
    await pumpCart(tester, locale: 'en', width: 320, textScale: 2);
    expect(tester.takeException(), isNull);

    final (RenderParagraph render, double needs) = paragraph(tester, 'Cart');
    expect(render.size.width, greaterThanOrEqualTo(needs - 0.5));
    expect(render.didExceedMaxLines, isFalse);
    expectInsideScreen(tester.getRect(find.text('Cart')), 320);
  });

  testWidgets('cart app bar 320-en-2x: the clear action is a shape', (
    tester,
  ) async {
    await pumpCart(tester, locale: 'en', width: 320, textScale: 2);

    // The label is gone from the bar and the glyph carries the action, with
    // the same tooltip so the action keeps its name for a screen reader.
    expect(find.widgetWithText(TextButton, 'Clear Cart'), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    expect(find.byTooltip('Clear Cart'), findsOneWidget);

    // The title and the action are not drawn on top of each other.
    expect(
      tester
          .getRect(find.text('Cart'))
          .overlaps(tester.getRect(find.byIcon(Icons.delete_outline))),
      isFalse,
    );
  });

  testWidgets('cart app bar 320-ar-1x: the Arabic title is whole', (
    tester,
  ) async {
    await pumpCart(tester, locale: 'ar', width: 320, textScale: 1);
    expect(tester.takeException(), isNull);

    final (RenderParagraph render, double needs) = paragraph(tester, 'السلة');
    expect(render.size.width, greaterThanOrEqualTo(needs - 0.5));
    expect(render.didExceedMaxLines, isFalse);
    expectInsideScreen(tester.getRect(find.text('السلة')), 320);
  });

  testWidgets('cart app bar 320-ar-2x: the Arabic title is whole', (
    tester,
  ) async {
    await pumpCart(tester, locale: 'ar', width: 320, textScale: 2);
    expect(tester.takeException(), isNull);

    final (RenderParagraph render, double needs) = paragraph(tester, 'السلة');
    // "السلة" needs 103.8dp in Cairo at 22sp with 2x text, and the bar has
    // 156dp for it once the clear-cart action has given way, so the Arabic
    // title is whole at 2x as well. The long name this replaced ("سلة
    // المشتريات", 183.3dp) could not fit and was ellipsised.
    expect(render.didExceedMaxLines, isFalse);
    expect(render.size.width, greaterThanOrEqualTo(needs - 0.5));
    expect(render.size.height, lessThan(59.4 * 1.5));
    expectInsideScreen(tester.getRect(find.text('السلة')), 320);
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
  });

  testWidgets('cart app bar 390-en-1x: the wide bar keeps its label', (
    tester,
  ) async {
    await pumpCart(tester, locale: 'en', width: 390, textScale: 1);
    expect(tester.takeException(), isNull);

    // Nothing moves on the phone the design was drawn on.
    expect(find.widgetWithText(TextButton, 'Clear Cart'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    final (RenderParagraph render, double needs) = paragraph(tester, 'Cart');
    expect(render.size.width, greaterThanOrEqualTo(needs - 0.5));
  });

  testWidgets('cart app bar 390-ar-1x: the wide bar keeps its label', (
    tester,
  ) async {
    await pumpCart(tester, locale: 'ar', width: 390, textScale: 1);
    expect(tester.takeException(), isNull);

    expect(find.widgetWithText(TextButton, 'تفريغ السلة'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    final (RenderParagraph render, double needs) = paragraph(tester, 'السلة');
    expect(render.size.width, greaterThanOrEqualTo(needs - 0.5));
  });

  testWidgets('cart 320-ar-2x: a store subtotal row keeps its amount inside', (
    tester,
  ) async {
    await pumpCart(
      tester,
      locale: 'ar',
      width: 320,
      textScale: 2,
      carts: [
        _store('a', 'سوبر ماركت النور', 291),
        _store('b', 'بقالة الأمانة', 74.5),
      ],
    );
    expect(tester.takeException(), isNull);

    // The list is lazy, so each store's row is checked as it is built.
    Future<void> checkStore(String amount) async {
      final Finder value = find.text(amount);
      expect(value, findsWidgets, reason: '$amount is not drawn');
      for (final Element element in value.evaluate()) {
        expectInsideScreen(
          tester.getRect(
            find.byElementPredicate((candidate) => candidate == element),
          ),
          320,
        );
      }
    }

    await checkStore('${formatMoney(291)} ج.م');
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    await checkStore('${formatMoney(74.5)} ج.م');

    // Every subtotal label that is built sits on the screen, none clipped.
    for (final Element element in find.text('المجموع الفرعي').evaluate()) {
      expectInsideScreen(
        tester.getRect(
          find.byElementPredicate((candidate) => candidate == element),
        ),
        320,
      );
    }
  });
}
