/// Large text on the two money summaries.
///
/// Before you write a width-dependent test in this app, one trap: a
/// TextPainter handed a TextStyle with no font family measures the fallback
/// face, where every character is about one em wide. Arabic words then report
/// roughly twice their rendered width and every row looks like it needs to
/// stack. Resolve the style against the ambient default first
/// (`DefaultTextStyle.of(context).style.merge(style)`), the way
/// `SummaryRow._widest` does, and the numbers agree with what is on screen.
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/cart_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

import '../../../helpers/golden_harness.dart';

/// The cart the break-it run photographed: 25 + 15006, subtotal 15031,
/// delivery 12.50, discount 5, total 15038.50.
class _FakeAuth extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _FixedLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => const UserLocation(
    latitude: 30.0,
    longitude: 31.0,
    detailedAddress: 'شارع التسعين الشمالي، التجمع الخامس، القاهرة الجديدة',
  );
}

/// One line at a seven-digit price: the case where the amount used to be
/// painted at four tenths of its size to stay on the stepper's line.
class _BigCart extends CartNotifier {
  @override
  Future<List<Cart>> build() async => <Cart>[
    Cart(
      id: 'c1',
      merchantId: 'm1',
      merchantName: 'مطعم الفراخ المشوية',
      items: const <CartItem>[
        CartItem(
          id: 'i2',
          productId: 'p2',
          productName: 'وجبة عائلية',
          quantity: 12,
          // A price the server could actually hold: numeric(10,2), so the
          // twelvefold is exact and the screen reconciles line by line.
          unitPrice: 102878.56,
          totalPrice: 1234542.72,
        ),
      ],
      subtotal: 1234567.72,
      deliveryFee: 12.5,
      discount: 5,
      // 1234567.72 + 12.50 - 5.00. The cart page renders the total the server
      // sends rather than recomputing it, so a fixture with a made-up total
      // draws a screen no reader can add up - which is a bad fixture, not a
      // defect, and it reads as one either way.
      total: 1234575.22,
      updatedAt: DateTime(2026, 12, 7),
    ),
  ];
}

class _Cart extends CartNotifier {
  @override
  Future<List<Cart>> build() async => <Cart>[
    Cart(
      id: 'c1',
      merchantId: 'm1',
      merchantName: 'مطعم الفراخ المشوية',
      items: const <CartItem>[
        CartItem(
          id: 'i1',
          productId: 'p1',
          productName: 'وجبة فراخ مشوية كبيرة مع أرز وخبز وسلطة وبيسي',
          quantity: 2,
          unitPrice: 12.5,
          totalPrice: 25,
        ),
        CartItem(
          id: 'i2',
          productId: 'p2',
          productName: 'Grilled chicken meal family size with rice and bread',
          quantity: 12,
          unitPrice: 1250.5,
          totalPrice: 15006,
        ),
      ],
      subtotal: 15031,
      deliveryFee: 12.5,
      discount: 5,
      total: 15038.5,
      updatedAt: DateTime(2026, 12, 7),
    ),
  ];
}

/// Every label the two summaries show, in Arabic.
const List<String> kLabels = <String>[
  'المجموع الفرعي',
  'رسوم التوصيل',
  'الخصم',
  'الإجمالي',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Fonts once, here: loading them inside a test schedules a system-font
    // relayout callback that outlives the tree and fails the next teardown.
    await loadGoldenFonts(
      cairoWeights: <int>[400, 500, 600, 700, 800],
      materialIcons: true,
    );
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    double width = 320,
    double scale = 2,
    CartNotifier Function()? cart,
  }) async {
    setGoldenViewport(tester, size: Size(width, 1600));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuth.new),
          userLocationProvider.overrideWith(_FixedLocation.new),
          cartProvider.overrideWith(cart ?? _Cart.new),
          multiStoreCartEnabledProvider.overrideWith((_) async => false),
          persistedCheckoutGroupIdProvider.overrideWith((_) async => null),
          cartMerchantMinOrderProvider.overrideWith(
            (Ref ref, String id) async => null,
          ),
          cartMerchantDeliveryMinutesProvider.overrideWith(
            (Ref ref, String id) async => 35,
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: Builder(
            builder: (BuildContext ctx) => MediaQuery(
              data: MediaQuery.of(ctx)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: page,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (page is CheckoutPage) {
      await tester.scrollUntilVisible(
        find.text('15038.50 ج.م').first,
        250,
        scrollable: find.byWidgetPredicate((Widget w) => w is Scrollable).first,
        maxScrolls: 40,
      );
      await tester.pumpAndSettle();
    }
  }

  /// A label may wrap at its spaces, never inside a word: in Arabic a word
  /// broken mid-way reads as damage, and on the total line it is the most-read
  /// word on the screen. Checks the rendered line of every character against
  /// the source words.
  void expectNoMidWordBreak(WidgetTester tester, String text) {
    final Finder finder = find.text(text);
    expect(finder, findsWidgets, reason: 'the label "$text" is not on screen');
    final RenderParagraph p = tester.renderObject<RenderParagraph>(
      finder.first,
    );
    // A line break consumes at least one space, so a label can never render
    // more lines than it has words. More lines than words means the break fell
    // inside a word: "الإجمالي" on two lines is one word on two lines, and in
    // Arabic that reads as damage.
    expect(
      p.didExceedMaxLines,
      isFalse,
      reason: 'the label "$text" is truncated, not shown in full',
    );
    final List<TextBox> boxes = p.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    final Set<String> lines = boxes
        .map((TextBox b) => b.top.toStringAsFixed(0))
        .toSet();
    final int words = text.split(' ').where((String w) => w.isNotEmpty).length;
    expect(
      lines.length,
      lessThanOrEqualTo(words),
      reason:
          'the label "$text" renders on ${lines.length} lines for $words '
          'word(s): a break fell inside a word',
    );
  }

  testWidgets('cart summary at 320dp Arabic 2x: no overflow, no word broken', (
    WidgetTester tester,
  ) async {
    await pump(tester, const CartPage());

    expect(
      tester.takeException(),
      isNull,
      reason: 'the cart row overflowed at 320dp with 2x text',
    );
    for (final String label in kLabels) {
      expectNoMidWordBreak(tester, label);
    }
    // Flush the page's fade animations so the tree disposes cleanly.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('checkout summary at 320dp Arabic 2x: no word broken', (
    WidgetTester tester,
  ) async {
    await pump(tester, const CheckoutPage());

    expect(tester.takeException(), isNull);
    for (final String label in kLabels) {
      expectNoMidWordBreak(tester, label);
    }
    await tester.pump(const Duration(seconds: 1));
  });

  // The stepper's line is the only place a customer reads the line total, and
  // it is a money figure. Inline it shrinks to fit whatever the stepper leaves;
  // past the floor it now takes a line of its own instead of being painted at
  // four tenths of the size the reader asked for.
  testWidgets('a seven-digit line total keeps its size at 320dp Arabic 2x', (
    WidgetTester tester,
  ) async {
    await pump(tester, const CartPage(), cart: _BigCart.new);
    expect(tester.takeException(), isNull);

    final Finder amount = find.textContaining('1234542.72');
    expect(amount, findsWidgets);
    final RenderParagraph p = tester.renderObject<RenderParagraph>(
      amount.first,
    );
    final TextPainter painter = TextPainter(
      text: TextSpan(text: p.text.toPlainText(), style: p.text.style),
      maxLines: 1,
      textDirection: Directionality.of(tester.element(amount.first)),
      textScaler: const TextScaler.linear(2),
    )..layout();
    final double natural = painter.width;
    // The paragraph keeps its natural size and a FittedBox scales it down to
    // the box it was given, so the painted width is the FittedBox's, not the
    // paragraph's - reading the paragraph reports a comfortable 100% while the
    // figure is painted at four tenths.
    final Finder fitted = find
        .ancestor(of: amount.first, matching: find.byType(FittedBox))
        .first;
    final double painted = tester.getSize(fitted).width;
    debugPrint(
      'line total: painted=${painted.toStringAsFixed(1)} '
      'natural=${natural.toStringAsFixed(1)} '
      'fit=${(painted / natural * 100).toStringAsFixed(1)}%',
    );
    expect(
      painted,
      greaterThanOrEqualTo(natural * 0.8),
      reason:
          'the figure is painted at '
          '${(painted / natural * 100).toStringAsFixed(1)}% of its size',
    );

    // And it sits on its own line, below the stepper, rather than beside it.
    final Rect stepper = tester.getRect(find.byIcon(Icons.add).first);
    expect(
      tester.getTopLeft(amount.first).dy,
      greaterThan(stepper.bottom),
      reason: 'the amount is still sharing the stepper line',
    );

    // And the extra line did not push the figure against the card's edge: the
    // card's own padding is what keeps it off the border, and a money figure
    // sitting on the boundary reads as clipped even when it is not.
    Rect? card;
    for (final Element e
        in find
            .ancestor(of: amount.first, matching: find.byType(Container))
            .evaluate()) {
      final Container c = e.widget as Container;
      final Decoration? d = c.decoration;
      if (d is BoxDecoration && d.border != null) {
        card = tester.getRect(find.byWidget(c));
        break;
      }
    }
    expect(card, isNotNull, reason: 'the item card was not found');
    final double below = card!.bottom - tester.getBottomLeft(amount.first).dy;
    debugPrint('amount sits ${below.toStringAsFixed(1)}dp above the card edge');
    expect(
      below,
      greaterThanOrEqualTo(8),
      reason: 'the figure is ${below.toStringAsFixed(1)}dp from the card edge',
    );
  });
}
