import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_orders_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/my_commission_rate_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(OrderCommission? c) => ProviderScope(
  overrides: [myOrderCommissionProvider('o1').overrideWith((ref) async => c)],
  child: const MaterialApp(
    localizationsDelegates: [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: [Locale('en')],
    home: Scaffold(body: OrderCommissionLines(orderId: 'o1')),
  ),
);

void main() {
  testWidgets('shows goods, commission and net from the settlement record', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(const OrderCommission(gross: 200, rate: 3, commission: 6, net: 194)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Goods'), findsOneWidget);
    expect(find.text('Commission (3%)'), findsOneWidget);
    // Whole amounts print whole, with no decimal point: 200 is "200", not
    // "200.00". The trailing space is what tells the two apart, since "200.00 "
    // contains "200.0" but not "200 ".
    expect(find.textContaining('200 '), findsOneWidget);
    expect(find.textContaining('-6 '), findsOneWidget);
    expect(find.textContaining('194 '), findsOneWidget);
  });

  testWidgets('a settled order with piastres keeps both of them', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const OrderCommission(
          gross: 200.5,
          rate: 3,
          commission: 6.02,
          net: 194.48,
        ),
      ),
    );
    await tester.pumpAndSettle();
    // A formatter that dropped the decimals would render these as 201, -6 and
    // 194; a whole-amount formatter must not touch the fraction.
    expect(find.textContaining('200.50 '), findsOneWidget);
    expect(find.textContaining('-6.02 '), findsOneWidget);
    expect(find.textContaining('194.48 '), findsOneWidget);
  });

  testWidgets('shows nothing when the order is not settled', (tester) async {
    await tester.pumpWidget(_app(null));
    await tester.pumpAndSettle();
    expect(find.text('Goods'), findsNothing);
  });
}
