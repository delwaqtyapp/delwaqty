import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/order_payments/customer_order_payments_card.dart';
import 'package:delwaqty/features/_shared/order_payments/merchant_order_payments_sheet.dart';
import 'package:delwaqty/features/_shared/order_payments/order_payments_repository.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

const _summary = {
  'order_id': 'o1',
  'total': 1000,
  'deposit_required': 300,
  'deposit_paid': 0,
  'paid': 0,
  'pending': 0,
  'outstanding': 1000,
};

Widget _app(
  Widget child, {
  String loc = 'en',
  Map<String, dynamic>? summary,
  List<Map<String, dynamic>> payments = const [],
}) => ProviderScope(
  overrides: [
    orderPaymentSummaryProvider.overrideWith(
      (ref, id) async => summary ?? _summary,
    ),
    orderPaymentsListProvider.overrideWith((ref, id) async => payments),
    merchantPaymentAccountsProvider.overrideWith(
      (ref, id) async => [
        {
          'id': 'a1',
          'method': 'instapay',
          'display_name': 'InstaPay',
          'account_name': 'Shop',
          'account_number': 'shop@instapay',
          'instructions': null,
          'is_active': true,
        },
      ],
    ),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: Locale(loc),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  parseAmountTests();
  testWidgets('customer sees the deposit and a pay button', (t) async {
    await t.pumpWidget(
      _app(const CustomerOrderPaymentsCard(orderId: 'o1', merchantId: 'm1')),
    );
    await t.pumpAndSettle();
    expect(find.text('Payments'), findsOneWidget);
    expect(find.text('Pay deposit'), findsOneWidget);
  });

  testWidgets('pay sheet shows the merchant account and submit', (t) async {
    t.view.physicalSize = const Size(800, 2200);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      _app(const CustomerOrderPaymentsCard(orderId: 'o1', merchantId: 'm1')),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Pay deposit'));
    await t.pumpAndSettle();
    expect(find.text('shop@instapay'), findsOneWidget);
    expect(find.text('I sent it'), findsOneWidget);
  });

  testWidgets('no pay button when nothing is outstanding', (t) async {
    await t.pumpWidget(
      _app(
        const CustomerOrderPaymentsCard(orderId: 'o1', merchantId: 'm1'),
        summary: {
          ..._summary,
          'deposit_required': null,
          'outstanding': 0,
          'paid': 1000,
        },
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Pay deposit'), findsNothing);
    expect(find.text('Pay remaining'), findsNothing);
  });

  testWidgets(
    'merchant sheet lists a pending payment with confirm and reject',
    (t) async {
      t.view.physicalSize = const Size(800, 2200);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        _app(
          SizedBox(
            height: 900,
            child: MerchantOrderPaymentsSheet(
              orderId: 'o1',
              controller: ScrollController(),
            ),
          ),
          payments: [
            {
              'id': 'p1',
              'amount': 300,
              'status': 'pending',
              'kind': 'deposit',
              'transfer_reference': 'R1',
              'proof_path': null,
            },
          ],
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Confirm received'), findsOneWidget);
      expect(find.text('Reject'), findsOneWidget);
      expect(find.text('Request a deposit'), findsOneWidget);
    },
  );
}

void parseAmountTests() {
  group('parseAmount', () {
    test('arabic digits and comma decimal', () {
      expect(parseOrderAmount('١٢٣٫٥'), 123.5);
      expect(parseOrderAmount('45,5'), 45.5);
      expect(parseOrderAmount('abc'), isNull);
    });
    test('thousands separator reads as thousands', () {
      expect(parseOrderAmount('1,000'), 1000);
      expect(parseOrderAmount('2,500'), 2500);
      expect(parseOrderAmount('١٬٠٠٠'), 1000);
      expect(parseOrderAmount('1,000.50'), 1000.50);
    });
    test('ambiguous shapes are refused, zero stays zero', () {
      expect(parseOrderAmount('12,345'), isNull);
      expect(parseOrderAmount('1.234'), isNull);
      expect(parseOrderAmount('0'), 0);
    });
  });
}
