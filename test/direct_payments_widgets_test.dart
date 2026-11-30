import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/data/topup_key_store.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_direct_methods_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_wallet_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/pending_handoffs.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/direct_order_card.dart';
import 'package:delwaqty/features/provider/merchant/presentation/widgets/order_transfer_flow.dart';

Widget directTestApp(
  Widget home,
  DirectPaymentsApi api, {
  String locale = 'ar',
  bool dark = false,
  double scale = 1,
}) => ProviderScope(
  overrides: [directPaymentsApiProvider.overrideWithValue(api)],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: Locale(locale),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: home,
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('methods load, disable switch on request, show server refusal', (
    tester,
  ) async {
    final api = DirectPaymentsApi(
      call: (name, params) async {
        if (name == 'merchant_set_direct_enabled')
          return {'ok': false, 'code': 'NOT_LIVE'};
        return {
          'ok': true,
          'direct_enabled': false,
          'methods': [
            {
              'id': 'method',
              'kind': 'instapay',
              'payee_masked': '•••XXX',
              'label': null,
            },
          ],
        };
      },
    );
    await tester.pumpWidget(
      directTestApp(
        const MerchantDirectMethodsPage(merchantId: 'selected-store'),
        api,
        locale: 'en',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('InstaPay'), findsOneWidget);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Direct transfers are not available yet. Your payment methods are saved.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('wallet shows lock state and sends a top-up request', (
    tester,
  ) async {
    Map<String, dynamic>? sent;
    final api = DirectPaymentsApi(
      call: (name, params) async {
        if (name == 'merchant_request_commission_topup') {
          sent = params;
          return {'ok': true, 'id': 'x'};
        }
        if (name == 'get_active_receiving_accounts') {
          return {
            'ok': true,
            'accounts': [
              {
                'method': 'instapay',
                'account_identifier': 'ACCT_A_PLACEHOLDER',
              },
              {
                'method': 'vodafone_cash',
                'account_identifier': 'ACCT_B_PLACEHOLDER',
              },
            ],
          };
        }
        return {
          'ok': true,
          'merchant_id': 'm',
          'currency': 'EGP',
          'status': {
            'state': 'locked',
            'balance': -42.5,
            'debt': 42.5,
            'debt_cap': 500,
            'grace_ends_at': '2026-12-01T00:00:00+02:00',
          },
          'ledger': [
            {
              'kind': 'commission',
              'order_ref': 'ABCD1234',
              'amount': -1.5,
              'balance_after': -42.5,
              'created_at': '2026-12-01T00:00:00+02:00',
            },
          ],
          'topups': [],
        };
      },
    );
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      directTestApp(
        const MerchantWalletPage(merchantId: 'selected-store'),
        api,
        locale: 'en',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('You owe the platform'), findsOneWidget);
    expect(find.text('InstaPay'), findsOneWidget);
    expect(find.text('Vodafone Cash'), findsOneWidget);
    expect(find.textContaining('ACCT_'), findsWidgets);
    expect(find.textContaining('unavailable'), findsNothing);
    expect(find.byType(SelectableText), findsNothing);
    expect(find.textContaining('Already sent a top-up'), findsNothing);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    await tester.tap(find.byIcon(Icons.copy).first);
    await tester.pump();
    expect(copied, 'ACCT_A_PLACEHOLDER');
    expect(find.textContaining('closed to new orders'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '100');
    await tester.ensureVisible(find.text('I sent a top-up'));
    await tester.tap(find.text('I sent a top-up'));
    await tester.pumpAndSettle();
    expect(sent?['p_amount'], 100);
    expect(sent?['p_merchant_id'], 'selected-store');
    expect(tester.takeException(), isNull);
  });
  testWidgets('without account details the help names the past-transfer case', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DirectPaymentsApi(
      call: (name, params) async {
        if (name == 'get_active_receiving_accounts') {
          return {'ok': true, 'accounts': []};
        }
        return {
          'ok': true,
          'merchant_id': 'm',
          'currency': 'EGP',
          'status': {
            'state': 'open',
            'balance': 0,
            'debt': 0,
            'debt_cap': 500,
            'grace_ends_at': null,
          },
          'ledger': [],
          'topups': [],
        };
      },
    );
    await tester.pumpWidget(
      directTestApp(
        const MerchantWalletPage(merchantId: 'm'),
        api,
        locale: 'en',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Payment details unavailable'), findsOneWidget);
    expect(find.textContaining('Already sent a top-up'), findsOneWidget);
    expect(
      find.textContaining('Send the amount to the platform'),
      findsNothing,
    );
  });
  testWidgets('handoff confirm needs the dialog and sends the order id', (
    tester,
  ) async {
    final calls = <String>[];
    final api = DirectPaymentsApi(
      call: (name, params) async {
        calls.add(name);
        if (name == 'my_pending_handoffs') {
          return {
            'ok': true,
            'items': [
              {
                'order_id': 'o-1',
                'order_ref': 'ABCD1234',
                'amount': 20,
                'state': 'pending',
                'role': 'driver',
                'my_confirmed': false,
              },
            ],
          };
        }
        if (name == 'confirm_handoff') expect(params['p_order_id'], 'o-1');
        return {'ok': true};
      },
    );
    await tester.pumpWidget(
      directTestApp(const PendingHandoffsSection(), api, locale: 'en'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('ABCD1234'), findsOneWidget);
    await tester.tap(
      find.widgetWithText(FilledButton, 'I received the delivery fee'),
    );
    await tester.pumpAndSettle();
    expect(calls, isNot(contains('confirm_handoff')));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, isNot(contains('confirm_handoff')));
  });
  testWidgets('top-up retry reuses its key, a changed amount gets a new one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final keys = <Object?>[];
    final api = DirectPaymentsApi(
      call: (name, params) async {
        if (name == 'merchant_request_commission_topup') {
          keys.add(params['p_idempotency_key']);
          if (keys.length < 3) throw Exception('lost');
          return {'ok': true, 'id': 'x'};
        }
        if (name == 'get_active_receiving_accounts') {
          return {'ok': true, 'accounts': []};
        }
        return {
          'ok': true,
          'merchant_id': 'm',
          'currency': 'EGP',
          'status': {
            'state': 'open',
            'balance': 0,
            'debt': 0,
            'debt_cap': 500,
            'grace_ends_at': null,
          },
          'ledger': [],
          'topups': [],
        };
      },
    );
    await tester.pumpWidget(
      directTestApp(
        const MerchantWalletPage(merchantId: 'm'),
        api,
        locale: 'en',
      ),
    );
    await tester.pumpAndSettle();
    Future<void> submit(String amount) async {
      await tester.enterText(find.byType(TextField).first, amount);
      await tester.ensureVisible(find.text('I sent a top-up'));
      await tester.tap(find.text('I sent a top-up'));
      await tester.pumpAndSettle();
    }

    await submit('100');
    await submit('100');
    await submit('200');
    expect(keys[0], keys[1]);
    expect(keys[2], isNot(keys[0]));
  });
  test(
    'top-up key survives restart for the same request, expires, and clears',
    () async {
      SharedPreferences.setMockInitialValues({});
      var t = DateTime(2026, 11, 30, 22);
      final a = TopupKeyStore(
        await SharedPreferences.getInstance(),
        now: () => t,
      );
      final k1 = await a.keyFor('m', 100, 'ref');
      // New store instance = app restart.
      final b = TopupKeyStore(
        await SharedPreferences.getInstance(),
        now: () => t,
      );
      expect(await b.keyFor('m', 100, 'ref'), k1);
      expect(await b.keyFor('m', 200, 'ref'), isNot(k1));
      final k3 = await b.keyFor('m', 100, 'ref');
      expect(k3, isNot(k1)); // replaced by the 200 attempt
      t = t.add(const Duration(hours: 25));
      expect(await b.keyFor('m', 100, 'ref'), isNot(k3));
      await b.clear('m');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('topup_key_m'), isNull);
      expect(k1.length, inInclusiveRange(8, 64));
    },
  );
  test('wallet amount parsing', () {
    expect(parseWalletAmount('٢٠٠'), 200);
    expect(parseWalletAmount('150,5'), 150.5);
    expect(parseWalletAmount('١٥٠٫٥٠'), 150.5);
    expect(parseWalletAmount('Infinity'), isNull);
    expect(parseWalletAmount('0'), isNull);
    expect(parseWalletAmount('-5'), isNull);
    expect(parseWalletAmount('1e9'), isNull);
    expect(parseWalletAmount(''), isNull);
  });
  testWidgets('customer quote acceptance sends the displayed quote and total', (
    t,
  ) async {
    Map<String, dynamic>? accepted;
    final api = DirectPaymentsApi(
      call: (name, params) async {
        if (name == 'respond_direct_quote') {
          accepted = params;
          return {'ok': true};
        }
        return {
          'ok': true,
          'direct': true,
          'state': 'awaiting_quote',
          'quote_id': 'quote',
          'quote_total': 120,
          'server_now': DateTime.now().toUtc().toIso8601String(),
          'open_quote': {
            'fee': 25,
            'status': 'driver_accepted',
            'expires_at': DateTime.now()
                .toUtc()
                .add(const Duration(minutes: 5))
                .toIso8601String(),
          },
        };
      },
    );
    await t.pumpWidget(
      directTestApp(
        const Scaffold(
          body: SingleChildScrollView(
            child: DirectOrderCard(
              orderId: 'order',
              actor: DirectActor.customer,
            ),
          ),
        ),
        api,
        locale: 'en',
      ),
    );
    await t.pumpAndSettle();
    await t.tap(
      find.widgetWithText(FilledButton, 'Accept delivery fee and total'),
    );
    await t.pumpAndSettle();
    expect(accepted, isNull);
    await t.tap(find.text('Confirm'));
    await t.pumpAndSettle();
    expect(accepted, {
      'p_order_id': 'order',
      'p_actor': 'customer',
      'p_accept': true,
      'p_quote_id': 'quote',
      'p_expected_fee': 25,
      'p_expected_total': 120,
    });
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('expired quote cannot be accepted', (t) async {
    final api = DirectPaymentsApi(
      call: (_, _) async => {
        'ok': true,
        'direct': true,
        'state': 'awaiting_quote',
        'quote_id': 'quote',
        'quote_total': 120,
        'server_now': DateTime.now().toUtc().toIso8601String(),
        'open_quote': {
          'fee': 25,
          'status': 'driver_accepted',
          'expires_at': '2020-01-01T00:00:00Z',
        },
      },
    );
    await t.pumpWidget(
      directTestApp(
        const Scaffold(
          body: DirectOrderCard(orderId: 'order', actor: DirectActor.customer),
        ),
        api,
        locale: 'en',
      ),
    );
    await t.pumpAndSettle();
    final button = t.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Accept delivery fee and total'),
    );
    expect(button.onPressed, isNull);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('failed transfer context fails closed, hides legacy form', (
    t,
  ) async {
    final api = DirectPaymentsApi(
      call: (_, _) async => {'ok': false, 'code': 'NOT_FOUND'},
    );
    await t.pumpWidget(
      directTestApp(
        const Scaffold(
          body: OrderTransferFlow(
            orderId: 'order',
            actor: DirectActor.customer,
            legacy: Text('legacy-test'),
          ),
        ),
        api,
        locale: 'en',
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('legacy-test'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
  });
  testWidgets('cancelled paid order shows merchant refund without payee read', (
    t,
  ) async {
    final api = DirectPaymentsApi(
      call: (name, _) async {
        expect(name, 'direct_payment_context');
        return {
          'ok': true,
          'direct': true,
          'state': 'cancelled',
          'refund_by_merchant': true,
        };
      },
    );
    await t.pumpWidget(
      directTestApp(
        const Scaffold(
          body: DirectOrderCard(orderId: 'order', actor: DirectActor.customer),
        ),
        api,
        locale: 'en',
      ),
    );
    await t.pumpAndSettle();
    expect(
      find.textContaining('contact the store for a direct refund'),
      findsOneWidget,
    );
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'cancel reload clears payee and transfer action without manual refresh',
    (t) async {
      var cancelled = false;
      final api = DirectPaymentsApi(
        call: (name, _) async {
          if (name == 'direct_payment_payee')
            return {
              'ok': true,
              'kind': 'instapay',
              'payee': 'PAYEE_PLACEHOLDER',
              'total': 120,
              'delivery_fee': 25,
            };
          return {
            'ok': true,
            'direct': true,
            'state': cancelled ? 'cancelled' : 'awaiting_payment',
            'refund_by_merchant': false,
          };
        },
      );
      Widget app(String status) => directTestApp(
        Scaffold(
          body: OrderTransferFlow(
            orderId: 'order',
            actor: DirectActor.customer,
            revision: status,
            legacy: const Text('legacy'),
          ),
        ),
        api,
        locale: 'en',
      );
      await t.pumpWidget(app('confirmed'));
      await t.pumpAndSettle();
      expect(find.textContaining('PAYEE_PLACEHOLDER'), findsOneWidget);
      cancelled = true;
      await t.pumpWidget(app('cancelled'));
      await t.pumpAndSettle();
      expect(find.textContaining('PAYEE_PLACEHOLDER'), findsNothing);
      expect(
        find.widgetWithText(FilledButton, 'I transferred the full amount'),
        findsNothing,
      );
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'selected store scopes list, enable and wallet for multi-store owner',
    (t) async {
      final calls = <String>[];
      final api = DirectPaymentsApi(
        call: (name, params) async {
          calls.add(name);
          if ([
            'merchant_list_payment_methods',
            'merchant_set_direct_enabled',
            'merchant_wallet_status',
          ].contains(name))
            expect(params['p_merchant_id'], 'store-B');
          if (name == 'merchant_wallet_status')
            return {
              'ok': true,
              'merchant_id': 'm',
              'currency': 'EGP',
              'status': {
                'state': 'locked',
                'balance': -42.5,
                'debt': 42.5,
                'debt_cap': 500,
                'grace_ends_at': '2026-12-01T00:00:00+02:00',
              },
              'ledger': [
                {
                  'kind': 'commission',
                  'order_ref': 'ABCD1234',
                  'amount': -1.5,
                  'balance_after': -42.5,
                  'created_at': '2026-12-01T00:00:00+02:00',
                },
              ],
              'topups': [],
            };
          return {
            'ok': true,
            'direct_enabled': false,
            'methods': [
              {
                'id': 'test',
                'kind': 'wallet',
                'payee_masked': '•••XXX',
                'label': null,
              },
            ],
          };
        },
      );
      await t.pumpWidget(
        directTestApp(
          const MerchantDirectMethodsPage(merchantId: 'store-B'),
          api,
          locale: 'en',
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byType(SwitchListTile));
      await t.pumpAndSettle();
      expect(calls, contains('merchant_set_direct_enabled'));
      await t.pumpWidget(
        directTestApp(
          const MerchantWalletPage(merchantId: 'store-B'),
          api,
          locale: 'en',
        ),
      );
      await t.pumpAndSettle();
      expect(calls, contains('merchant_wallet_status'));
      await t.pumpWidget(const SizedBox());
    },
  );
}
