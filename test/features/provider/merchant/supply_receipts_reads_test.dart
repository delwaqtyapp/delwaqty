// What the supply-receipts card must not say, and in what order it must not say
// it.
//
// Three of these tests are sequences rather than single calls: the defect they
// pin is a guard that is right in the code and inert in the order the responses
// land, which no one-call test can see. The rest pin the two readings the card
// used to take from the device instead of from Cairo.
import 'dart:async';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_wallet_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/supply_receipts_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget home, DirectPaymentsApi api, {String locale = 'en'}) =>
    ProviderScope(
      overrides: [directPaymentsApiProvider.overrideWithValue(api)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: Locale(locale),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme(),
        home: home,
      ),
    );

Widget _cardApp(Widget child, {String locale = 'en'}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  locale: Locale(locale),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: AppTheme.lightTheme(),
  home: Scaffold(body: child),
);

/// The shop the page can render without anything else being wrong: the wallet
/// and the summary are the ones 851's seed describes.
Map<String, dynamic> _summary() => {
  'ok': true,
  'code': 'OK',
  'account_type': 'merchant',
  'account_id': 'm1',
  'available': 194.00,
  'shortfall': 0,
  'owed_to_you': 200.00,
  'earnings': 170.00,
  'compensations': 30.00,
  'dues': 6.00,
  'prepaid_credit': 0,
  'payouts': 0,
  'earnings_direct': 0,
  'cash_goods_held': null,
  'cash_goods_due_at': null,
  'dues_known': true,
  'has_activity': true,
  'currency': 'EGP',
  'as_of': '2026-12-06T06:00:00Z',
};

Map<String, dynamic> _status() => {
  'ok': true,
  'merchant_id': 'm1',
  'currency': 'EGP',
  'status': {
    'state': 'open',
    'balance': -6.00,
    'debt': 6.00,
    'debt_cap': 500,
    'grace_ends_at': null,
  },
  'ledger': <dynamic>[],
  'topups': <dynamic>[],
};

Map<String, dynamic> _row({num? amount, String currency = 'EGP'}) => {
  'method': 'cash',
  'amount': amount,
  'currency': currency,
  'order_ref': 'ABCD1024',
  'order_id': 'o-1',
  'occurred_at': '2026-12-07T05:40:00+00:00',
  'source': 'cash_handover',
  'settled_via': 'handoff_confirmed',
  'shortfall': null,
  'delivery_fee': null,
  'payer_name': 'أحمد محمود',
};

/// One range's answer. [rowAmount] is deliberately different from [total] in the
/// sequence tests, so "the total on screen" can be asserted as one exact string
/// instead of a substring the row would also match.
Map<String, dynamic> _receipts({
  required num total,
  String currency = 'EGP',
  String rowCurrency = 'EGP',
  num? rowAmount,
  int count = 1,
}) => {
  'ok': true,
  'merchant_id': 'm1',
  'count': count,
  'total': total,
  'fee_total': null,
  'currency': currency,
  'receipts': [_row(amount: rowAmount ?? total, currency: rowCurrency)],
  'totals': <dynamic>[],
  'as_of': '2026-12-07T09:00:00+00:00',
  'pending_total': null,
  'pending': <dynamic>[],
};

/// Hands every `merchant_receipts` call its own gate, so a test can land the
/// responses in whatever order it likes.
class _GatedReceipts {
  final gates = <Completer<Object?>>[];
  final params = <Map<String, dynamic>>[];

  DirectPaymentsApi get api => DirectPaymentsApi(
    call: (name, p) async {
      if (name == 'merchant_receipts') {
        final gate = Completer<Object?>();
        gates.add(gate);
        params.add(p);
        return gate.future;
      }
      return switch (name) {
        'my_wallet_summary' => _summary(),
        'merchant_wallet_status' => _status(),
        'get_active_receiving_accounts' => {
          'ok': true,
          'accounts': <dynamic>[],
        },
        'merchant_list_commission_topups' => {
          'ok': true,
          'topups': <dynamic>[],
        },
        'my_pending_handoffs' => {'ok': true, 'items': <dynamic>[]},
        _ => {'ok': true},
      };
    },
  );
}

/// A failed read: 1057 answers `ok: false` and the adapter throws.
const _failed = {'ok': false, 'code': 'RPC_TIMEOUT'};

/// A figure as the card writes it. `amountWithCurrency` joins the amount and the
/// currency with a non-breaking space, so an exact match on the source text never
/// finds it.
Finder moneyText(String expected) => find.byWidgetPredicate(
  (w) => w is Text && (w.data ?? '').replaceAll('\u00A0', ' ') == expected,
);

void main() {
  // Arabic counts do not take one suffix. One is singular, two is the dual,
  // three to ten take the plural, eleven and up go back to the singular - so a
  // plain "{count} إيصالات" prints wrong Arabic for 1, 2 and everything from 11.
  // These are the boundaries, not samples: the badge read "1 إيصالات" on the rendered card.
  test('the receipts count badge follows the Arabic number rules', () async {
    final l = await AppLocalizations.delegate.load(const Locale('ar'));
    expect(l.supplyReceiptsCount(1), 'إيصال واحد');
    expect(l.supplyReceiptsCount(2), 'إيصالان');
    expect(l.supplyReceiptsCount(3), '3 إيصالات');
    expect(l.supplyReceiptsCount(10), '10 إيصالات');
    expect(l.supplyReceiptsCount(11), '11 إيصالًا');
    expect(l.supplyReceiptsCount(100), '100 إيصال');
  });

  test('the receipts count badge in English is singular for one', () async {
    final l = await AppLocalizations.delegate.load(const Locale('en'));
    expect(l.supplyReceiptsCount(1), '1 receipt');
    expect(l.supplyReceiptsCount(2), '2 receipts');
  });

  Future<void> pumpWallet(WidgetTester tester, DirectPaymentsApi api) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(const MerchantWalletPage(merchantId: 'm1'), api),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  Future<void> tapRange(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(ChoiceChip, label));
    await tester.pump();
  }

  testWidgets('a read that lands while a newer one is open changes nothing', (
    tester,
  ) async {
    final gated = _GatedReceipts();
    await pumpWallet(tester, gated.api);
    expect(gated.gates, hasLength(1), reason: 'the first read is اليوم');
    gated.gates[0].complete(_receipts(total: 100, rowAmount: 11));
    await settle(tester);
    expect(moneyText('100.00 EGP'), findsOneWidget);

    await tapRange(tester, 'This month');
    await tapRange(tester, 'All');
    expect(gated.gates, hasLength(3));

    // الشهر's read comes back while الكل is still open. It is no longer the
    // answer to anything on screen.
    gated.gates[1].complete(_receipts(total: 200, rowAmount: 22));
    await settle(tester);
    expect(
      moneyText('200.00 EGP'),
      findsNothing,
      reason: 'a read for another range must not write its rows',
    );
    expect(
      find.byType(CircularProgressIndicator),
      findsWidgets,
      reason: 'and must not clear the spinner the newer read is holding',
    );

    gated.gates[2].complete(_receipts(total: 700, rowAmount: 77));
    await settle(tester);
    expect(moneyText('700.00 EGP'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('the newest read wins when an older one lands last', (
    tester,
  ) async {
    final gated = _GatedReceipts();
    await pumpWallet(tester, gated.api);
    gated.gates[0].complete(_receipts(total: 100, rowAmount: 11));
    await settle(tester);

    await tapRange(tester, 'This month');
    await tapRange(tester, 'All');

    gated.gates[2].complete(_receipts(total: 700, rowAmount: 77));
    await settle(tester);
    expect(moneyText('700.00 EGP'), findsOneWidget);

    gated.gates[1].complete(_receipts(total: 200, rowAmount: 22));
    await settle(tester);
    expect(
      moneyText('700.00 EGP'),
      findsOneWidget,
      reason: 'the range on screen is الكل, and its read landed',
    );
    expect(moneyText('200.00 EGP'), findsNothing);
  });

  testWidgets('a failed read for a new range leaves no rows under it', (
    tester,
  ) async {
    final gated = _GatedReceipts();
    await pumpWallet(tester, gated.api);
    gated.gates[0].complete(_receipts(total: 100, rowAmount: 11));
    await settle(tester);
    expect(moneyText('100.00 EGP'), findsOneWidget);

    await tapRange(tester, 'This month');
    gated.gates[1].complete(_failed);
    await settle(tester);

    final l = lookupAppLocalizations(const Locale('en'));
    expect(
      moneyText('100.00 EGP'),
      findsNothing,
      reason: 'those rows answer اليوم, not الشهر',
    );
    expect(find.text(l.supplyReceiptsRangeFailed), findsOneWidget);
    expect(
      find.text(l.supplyReceiptsEmptyTitle),
      findsNothing,
      reason: 'a failed read is not "no receipts"',
    );
    expect(find.text(l.retry), findsOneWidget);
  });

  testWidgets('a failed refresh of the same range keeps its rows and says so', (
    tester,
  ) async {
    final gated = _GatedReceipts();
    await pumpWallet(tester, gated.api);
    gated.gates[0].complete(_receipts(total: 100, rowAmount: 11));
    await settle(tester);

    await tester.tap(find.byIcon(Icons.refresh));
    await settle(tester);
    expect(
      gated.gates,
      hasLength(2),
      reason: 'a refresh re-reads the receipts',
    );

    gated.gates[1].complete(_failed);
    await settle(tester);

    final l = lookupAppLocalizations(const Locale('en'));
    expect(
      moneyText('100.00 EGP'),
      findsOneWidget,
      reason:
          'the rows stay: an empty card would claim the shop was paid nothing',
    );
    expect(find.text(l.supplyReceiptsRefreshFailed), findsOneWidget);
    expect(find.text(l.supplyReceiptsEmptyTitle), findsNothing);
  });

  testWidgets('today and this month are asked for as calendar days', (
    tester,
  ) async {
    final gated = _GatedReceipts();
    await pumpWallet(tester, gated.api);
    gated.gates[0].complete(_receipts(total: 100, rowAmount: 11));
    await settle(tester);

    final today = gated.params[0];
    expect(today['p_from'], today['p_to']);
    expect(today['p_from'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));

    await tapRange(tester, 'This month');
    gated.gates[1].complete(_receipts(total: 200, rowAmount: 22));
    await settle(tester);
    final month = gated.params[1];
    expect(month['p_from'], endsWith('-01'));
    expect(month['p_to'], today['p_to']);

    await tapRange(tester, 'All');
    gated.gates[2].complete(_receipts(total: 700, rowAmount: 77));
    await settle(tester);
    expect(gated.params[2]['p_from'], isNull);
    expect(gated.params[2]['p_to'], isNull);
  });

  group('the Cairo clock', () {
    test(
      'a receipt just after Cairo midnight is that day, not the device day',
      () {
        // 22:30Z is 00:30 on the 8th in Cairo (+02:00). The device in this test
        // runs on UTC, which is where the old `.toLocal()` read it as 22:30.
        final at = DateTime.utc(2026, 12, 7, 22, 30);
        final now = DateTime.utc(2026, 12, 7, 22, 45);
        expect(supplyReceiptsClock(at, now: now), '00:30');
      },
    );

    test('the day prefix is Cairo day too', () {
      final at = DateTime.utc(2026, 12, 7, 20, 0); // 22:00 on the 7th in Cairo
      final now = DateTime.utc(2026, 12, 7, 22, 30); // 00:30 on the 8th
      expect(supplyReceiptsClock(at, now: now), '07/12 22:00');
    });
  });

  group('the currency a figure is written in', () {
    test('the app currency keeps its symbol, anything else keeps its code', () {
      final l = lookupAppLocalizations(const Locale('ar'));
      expect(supplyReceiptsCurrency('EGP', l), l.currencySymbol);
      expect(supplyReceiptsCurrency('', l), l.currencySymbol);
      expect(supplyReceiptsCurrency(null, l), l.currencySymbol);
      expect(supplyReceiptsCurrency('usd', l), 'USD');
    });

    testWidgets('a USD range prints USD, not the app symbol', (tester) async {
      await tester.pumpWidget(
        _cardApp(
          SupplyReceiptsCard(
            receipts: MerchantReceipts.fromJson(
              _receipts(total: 500, currency: 'USD', rowCurrency: 'USD'),
            ),
            range: SupplyReceiptsRange.today,
            rowsRange: SupplyReceiptsRange.today,
            onRange: (_) {},
          ),
          locale: 'ar',
        ),
      );
      await tester.pump();
      // The total and the row: two figures, both in USD.
      expect(find.textContaining('USD'), findsNWidgets(2));
      expect(find.textContaining('ج.م'), findsNothing);
    });

    testWidgets('an EGP range still prints the app symbol', (tester) async {
      await tester.pumpWidget(
        _cardApp(
          SupplyReceiptsCard(
            receipts: MerchantReceipts.fromJson(_receipts(total: 500)),
            range: SupplyReceiptsRange.today,
            rowsRange: SupplyReceiptsRange.today,
            onRange: (_) {},
          ),
          locale: 'ar',
        ),
      );
      await tester.pump();
      expect(find.textContaining('ج.م'), findsNWidgets(2));
      expect(find.textContaining('USD'), findsNothing);
    });
  });
}
