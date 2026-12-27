import 'dart:async';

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
    SharedPreferences.setMockInitialValues({});
    final api = DirectPaymentsApi(
      userId: () => 'u1',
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
        if (name == 'my_wallet_summary') {
          // 851's wallet: the 42.50 owed is the shop's dues, not a balance.
          return {
            'ok': true,
            'code': 'OK',
            'account_type': 'merchant',
            'account_id': 'm',
            'available': 0,
            'shortfall': 42.5,
            'owed_to_you': 0,
            'earnings': 0,
            'compensations': 0,
            'dues': 42.5,
            'prepaid_credit': 0,
            'earnings_direct': 0,
            'dues_known': true,
            'has_activity': true,
            'currency': 'EGP',
            'as_of': '2026-12-01T00:00:00+02:00',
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
    expect(find.text('You owe'), findsOneWidget);
    expect(find.textContaining('42.50'), findsOneWidget);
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
  testWidgets(
    'wallet shows credited amount, reason and reply from the outcome list',
    (tester) async {
      final api = DirectPaymentsApi(
        call: (name, params) async {
          if (name == 'get_active_receiving_accounts') {
            return {'ok': true, 'accounts': []};
          }
          if (name == 'merchant_list_commission_topups') {
            return {
              'ok': true,
              'topups': [
                {
                  'id': 't1',
                  'amount': 100,
                  'reference': 'r1',
                  'status': 'approved',
                  'created_at': '2026-11-28T10:00:00+02:00',
                  'approved_amount': 80,
                  'review_reason': 'received less',
                  'review_proof_path': 'owner/reply.jpg',
                },
                {
                  'id': 't2',
                  'amount': 50,
                  'reference': 'r2',
                  'status': 'rejected',
                  'created_at': '2026-11-29T10:00:00+02:00',
                  'review_reason': 'no matching transfer',
                },
              ],
            };
          }
          return {
            'ok': true,
            'merchant_id': 'm',
            'currency': 'EGP',
            'status': {
              'state': 'open',
              'balance': 80,
              'debt': 0,
              'debt_cap': 500,
              'grace_ends_at': null,
            },
            'ledger': [],
            'topups': [
              {
                'id': 'legacy',
                'amount': 999,
                'status': 'pending',
                'created_at': '2026-11-01T00:00:00+02:00',
              },
            ],
          };
        },
      );
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        directTestApp(
          const MerchantWalletPage(merchantId: 'm'),
          api,
          locale: 'en',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Top-up requests'), findsOneWidget);
      expect(find.textContaining('Credited'), findsWidgets);
      expect(find.textContaining('of the requested'), findsOneWidget);
      expect(find.textContaining('Note: received less'), findsOneWidget);
      expect(find.textContaining('Note: no matching transfer'), findsOneWidget);
      expect(find.byIcon(Icons.receipt_long), findsOneWidget);
      // the rich outcome list replaces the basic wallet-status rows
      expect(find.textContaining('999'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'wallet falls back to the basic list when outcomes are unavailable',
    (tester) async {
      final api = DirectPaymentsApi(
        call: (name, params) async {
          if (name == 'get_active_receiving_accounts') {
            return {'ok': true, 'accounts': []};
          }
          if (name == 'merchant_list_commission_topups') {
            throw Exception('function not found');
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
            'topups': [
              {
                'id': 'legacy',
                'amount': 75,
                'status': 'pending',
                'created_at': '2026-11-01T00:00:00+02:00',
              },
            ],
          };
        },
      );
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        directTestApp(
          const MerchantWalletPage(merchantId: 'm'),
          api,
          locale: 'en',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Top-up requests'), findsOneWidget);
      expect(find.textContaining('Waiting for review'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  Map<String, dynamic> handoffRows() => {
    'ok': true,
    'items': [
      {
        'order_id': 'o-1',
        'order_ref': 'ABCD1234',
        'amount': 20,
        'state': 'pending',
        'role': 'driver',
        'my_confirmed': false,
        'merchant_id': 'm1',
        'merchant_name': 'Alpha Mart',
      },
      {
        'order_id': 'o-2',
        'order_ref': 'EF567890',
        'amount': 35.5,
        'state': 'complaint',
        'role': 'driver',
        'my_confirmed': false,
        'merchant_id': 'm1',
        'merchant_name': 'Alpha Mart',
      },
      {
        'order_id': 'o-3',
        'order_ref': 'GH246810',
        'amount': 10,
        'state': 'pending',
        'role': 'merchant',
        'my_confirmed': true,
        'merchant_id': 'm1',
        'merchant_name': 'Alpha Mart',
      },
      {
        'order_id': 'o-4',
        'order_ref': 'IJ135791',
        'amount': 12,
        'state': 'pending',
        'role': 'merchant',
        'my_confirmed': false,
        'merchant_id': 'm2',
        'merchant_name': 'Beta Shop',
      },
    ],
  };

  testWidgets('handoff states, both sides can complain, validation and sends', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    Map<String, dynamic>? complaint;
    final api = DirectPaymentsApi(
      call: (name, params) async {
        calls.add(name);
        if (name == 'my_pending_handoffs') return handoffRows();
        if (name == 'driver_file_handoff_complaint') complaint = params;
        return {'ok': true};
      },
    );
    await tester.pumpWidget(
      directTestApp(
        const Scaffold(
          body: SingleChildScrollView(child: PendingHandoffsSection()),
        ),
        api,
        locale: 'en',
      ),
    );
    await tester.pumpAndSettle();
    // awaiting-self (driver and merchant), awaiting-other, complaint review
    expect(find.textContaining('ABCD1234'), findsOneWidget);
    expect(
      find.text('Report sent. The platform is reviewing it.'),
      findsOneWidget,
    );
    expect(
      find.text('You confirmed. Waiting for the other side to confirm.'),
      findsOneWidget,
    );
    expect(find.byType(FilledButton), findsNWidgets(2));
    // Both sides can report, and confirming does not take the action away: the case 1395 exists
    // for is a captain who confirmed and was not paid, so the action follows the server's rule -
    // every row that is neither settled nor already in complaint, whichever side owns it.
    expect(
      find.widgetWithText(TextButton, 'Report a problem'),
      findsNWidgets(3),
    );
    for (final ref in ['ABCD1234', 'GH246810', 'IJ135791']) {
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.textContaining(ref),
            matching: find.byType(Card),
          ),
          matching: find.widgetWithText(TextButton, 'Report a problem'),
        ),
        findsOneWidget,
        reason: '$ref should offer the complaint action',
      );
    }
    // EF567890 is already in complaint, where the server answers `already`: the app offers nothing.
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.textContaining('EF567890'),
          matching: find.byType(Card),
        ),
        matching: find.widgetWithText(TextButton, 'Report a problem'),
      ),
      findsNothing,
    );
    // Confirm needs the dialog, which names the order and the amount.
    await tester.tap(
      find.widgetWithText(FilledButton, 'I received the delivery fee'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('ABCD1234'), findsNWidgets(2));
    expect(find.textContaining('20.00 EGP'), findsNWidgets(2));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, isNot(contains('confirm_handoff')));
    // The complaint dialog names the same order, and a too-short reason keeps
    // it open with an inline message.
    await tester.tap(find.widgetWithText(TextButton, 'Report a problem').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('ABCD1234'), findsNWidgets(2));
    await tester.enterText(find.byType(TextField), 'ab');
    await tester.tap(find.widgetWithText(FilledButton, 'Report a problem'));
    await tester.pumpAndSettle();
    expect(find.text('At least 3 characters.'), findsOneWidget);
    expect(calls, isNot(contains('driver_file_handoff_complaint')));
    await tester.enterText(find.byType(TextField), 'not paid');
    await tester.tap(find.widgetWithText(FilledButton, 'Report a problem'));
    await tester.pumpAndSettle();
    expect(complaint?['p_order_id'], 'o-1');
    expect(complaint?['p_reason'], 'not paid');
    expect(tester.takeException(), isNull);
  });

  testWidgets('handoff server codes map to specific messages and reload', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var loads = 0;
    final api = DirectPaymentsApi(
      call: (name, params) async {
        if (name == 'my_pending_handoffs') {
          loads++;
          return handoffRows();
        }
        return {'ok': false, 'code': 'INVALID_STATE'};
      },
    );
    await tester.pumpWidget(
      directTestApp(
        const Scaffold(
          body: SingleChildScrollView(child: PendingHandoffsSection()),
        ),
        api,
        locale: 'en',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(FilledButton, 'I received the delivery fee'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('already changed'), findsOneWidget);
    expect(loads, 2);
  });

  testWidgets('handoff load failure shows a retry line, not an empty list', (
    tester,
  ) async {
    var fail = true;
    final api = DirectPaymentsApi(
      call: (name, params) async {
        if (fail) throw Exception('offline');
        return handoffRows();
      },
    );
    await tester.pumpWidget(
      directTestApp(
        const Scaffold(
          body: SingleChildScrollView(child: PendingHandoffsSection()),
        ),
        api,
        locale: 'en',
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Could not load delivery fee confirmations.'),
      findsOneWidget,
    );
    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not load delivery fee confirmations.'),
      findsNothing,
    );
    expect(find.textContaining('ABCD1234'), findsOneWidget);
  });

  testWidgets(
    'overlapping reloads: an older response never overwrites a newer one',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final releases = <void Function(Map<String, dynamic>)>[];
      final payloads = <Map<String, dynamic>>[
        {
          'ok': true,
          'items': [
            {
              'order_id': 'o-old',
              'order_ref': 'OLD11111',
              'amount': 5,
              'state': 'pending',
              'role': 'merchant',
              'my_confirmed': false,
              'merchant_id': 'm1',
            },
          ],
        },
        {
          'ok': true,
          'items': [
            {
              'order_id': 'o-new',
              'order_ref': 'NEW22222',
              'amount': 6,
              'state': 'pending',
              'role': 'merchant',
              'my_confirmed': false,
              'merchant_id': 'm1',
            },
          ],
        },
      ];
      var n = 0;
      final key = GlobalKey<PendingHandoffsSectionState>();
      final api = DirectPaymentsApi(
        userId: () => 'u1',
        call: (name, params) {
          final i = n++;
          final c = Completer<Map<String, dynamic>>();
          releases.add(c.complete);
          return c.future;
        },
      );
      await tester.pumpWidget(
        directTestApp(
          Scaffold(
            body: SingleChildScrollView(
              child: PendingHandoffsSection(key: key),
            ),
          ),
          api,
          locale: 'en',
        ),
      );
      await tester.pump();
      // Start a second reload before the first response lands.
      unawaited(key.currentState!.reload());
      await tester.pump();
      // The newer request finishes first, then the older one.
      releases[1](payloads[1]);
      await tester.pumpAndSettle();
      releases[0](payloads[0]);
      await tester.pumpAndSettle();
      expect(find.textContaining('NEW22222'), findsOneWidget);
      expect(find.textContaining('OLD11111'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('account switch clears the previous account rows immediately', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var uid = 'u1';
    final releases = <void Function(Map<String, dynamic>)>[];
    final api = DirectPaymentsApi(
      userId: () => uid,
      call: (name, params) {
        final c = Completer<Map<String, dynamic>>();
        releases.add(c.complete);
        return c.future;
      },
    );
    await tester.pumpWidget(
      directTestApp(
        const Scaffold(
          body: SingleChildScrollView(child: PendingHandoffsSection()),
        ),
        api,
        locale: 'en',
      ),
    );
    await tester.pump();
    releases[0]({
      'ok': true,
      'items': [
        {
          'order_id': 'o-1',
          'order_ref': 'STALE999',
          'amount': 5,
          'state': 'pending',
          'role': 'merchant',
          'my_confirmed': false,
          'merchant_id': 'm1',
        },
      ],
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('STALE999'), findsOneWidget);
    // The account changes (in the app this rebuilds the page): the stale
    // rows disappear without waiting for the new account's load, which then
    // returns nothing.
    uid = 'u2';
    await tester.pumpWidget(
      directTestApp(
        const Scaffold(
          body: SingleChildScrollView(child: PendingHandoffsSection()),
        ),
        api,
        locale: 'en',
      ),
    );
    await tester.pump();
    expect(find.textContaining('STALE999'), findsNothing);
    releases[1]({'ok': true, 'items': []});
    await tester.pumpAndSettle();
    expect(find.textContaining('STALE999'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  Map<String, dynamic> walletOpen() => {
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

  testWidgets(
    'a shop wallet shows only its own handoffs, unscoped labels the shop',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DirectPaymentsApi(
        call: (name, params) async => handoffRows(),
      );
      await tester.pumpWidget(
        directTestApp(
          const Scaffold(
            body: SingleChildScrollView(
              child: PendingHandoffsSection(merchantId: 'm1'),
            ),
          ),
          api,
          locale: 'en',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('ABCD1234'), findsOneWidget);
      expect(find.textContaining('IJ135791'), findsNothing);
      await tester.pumpWidget(
        directTestApp(
          const Scaffold(
            body: SingleChildScrollView(child: PendingHandoffsSection()),
          ),
          api,
          locale: 'en',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('IJ135791'), findsOneWidget);
      expect(find.text('Shop: Beta Shop'), findsOneWidget);
      expect(find.text('Shop: Alpha Mart'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'scoped page without server shop context says so, never a false empty',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var loads = 0;
      final api = DirectPaymentsApi(
        call: (name, params) async {
          loads++;
          // The server predates the shop-context field: no merchant_id keys.
          return {
            'ok': true,
            'items': [
              {
                'order_id': 'o-1',
                'order_ref': 'ABCD1234',
                'amount': 20,
                'state': 'pending',
                'role': 'merchant',
                'my_confirmed': false,
              },
            ],
          };
        },
      );
      await tester.pumpWidget(
        directTestApp(
          const Scaffold(
            body: SingleChildScrollView(
              child: PendingHandoffsSection(merchantId: 'm1'),
            ),
          ),
          api,
          locale: 'en',
        ),
      );
      await tester.pumpAndSettle();
      // Not a false empty list, and the row is not shown either.
      expect(
        find.text(
          'Delivery fee confirmations are being updated. Retry in a moment.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('ABCD1234'), findsNothing);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(loads, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'account switch during a top-up clears only the initiator key and applies nothing to the visible wallet',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      // Another account has its own unfinished request stored for this shop.
      final seeded = await TopupKeyStore(await SharedPreferences.getInstance())
          .keyFor('u2', 'm', 100, null);
      var uid = 'u1';
      var walletLoads = 0;
      Object? sentKey;
      final api = DirectPaymentsApi(
        userId: () => uid,
        call: (name, params) async {
          if (name == 'merchant_request_commission_topup') {
            sentKey = params['p_idempotency_key'];
            uid = 'u2'; // the account changes while the request is in flight
            return {'ok': true, 'id': 'x'};
          }
          if (name == 'merchant_wallet_status') walletLoads++;
          if (name == 'get_active_receiving_accounts') {
            return {'ok': true, 'accounts': []};
          }
          if (name == 'my_pending_handoffs') return {'ok': true, 'items': []};
          return walletOpen();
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
      await tester.enterText(find.byType(TextField).first, '100');
      await tester.ensureVisible(find.text('I sent a top-up'));
      await tester.tap(find.text('I sent a top-up'));
      await tester.pumpAndSettle();
      expect(sentKey, isNotNull);
      // The other account's stored key survived; only the initiator's slot
      // was cleared after the accepted request.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().length, 1);
      expect(await TopupKeyStore(prefs).keyFor('u2', 'm', 100, null), seeded);
      // No completion is applied to a wallet that is not the initiator's.
      expect(
        find.text('Top-up request sent. It will be credited after review.'),
        findsNothing,
      );
      expect(walletLoads, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('top-up retry reuses its key, a changed amount gets a new one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final keys = <Object?>[];
    final api = DirectPaymentsApi(
      userId: () => 'u1',
      call: (name, params) async {
        if (name == 'merchant_request_commission_topup') {
          keys.add(params['p_idempotency_key']);
          if (keys.length < 3) throw Exception('lost');
          return {'ok': true, 'id': 'x'};
        }
        if (name == 'get_active_receiving_accounts') {
          return {'ok': true, 'accounts': []};
        }
        if (name == 'my_pending_handoffs') return {'ok': true, 'items': []};
        return walletOpen();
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

  testWidgets(
    'top-up without a signed-in user fails closed and sends nothing',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      var sent = false;
      final api = DirectPaymentsApi(
        userId: () => null,
        call: (name, params) async {
          if (name == 'merchant_request_commission_topup') sent = true;
          if (name == 'get_active_receiving_accounts') {
            return {'ok': true, 'accounts': []};
          }
          if (name == 'my_pending_handoffs') return {'ok': true, 'items': []};
          return walletOpen();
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
      await tester.enterText(find.byType(TextField).first, '100');
      await tester.ensureVisible(find.text('I sent a top-up'));
      await tester.tap(find.text('I sent a top-up'));
      await tester.pumpAndSettle();
      expect(sent, isFalse);
      expect(find.textContaining('nothing was sent'), findsOneWidget);
    },
  );

  test(
    'top-up key: stable SHA-256 fingerprints, per-user scope, restart, expiry',
    () async {
      // Fixed vectors: the digest must never depend on the Dart process or version.
      expect(
        TopupKeyStore.fingerprint(100, 'ref'),
        'b19445a877363dd1f317b253d60109ce7fbda0d8cebd858f3c5f2edcd4a7e724',
      );
      expect(
        TopupKeyStore.fingerprint(100, null),
        '65780933d603414e5af265fe663431f151df16911e075965bcbd0f35ceb4b9bc',
      );
      expect(
        TopupKeyStore.fingerprint(100.0, ' مرجع '),
        'e6d2a7bf5bb43694f118f5673b4667445ae036d3967cf99449c19a68bcc575e9',
      );
      SharedPreferences.setMockInitialValues({});
      var t = DateTime(2026, 11, 30, 22);
      final a = TopupKeyStore(
        await SharedPreferences.getInstance(),
        now: () => t,
      );
      final k1 = await a.keyFor('u1', 'm', 100, 'ref');
      final b = TopupKeyStore(
        await SharedPreferences.getInstance(),
        now: () => t,
      );
      expect(await b.keyFor('u1', 'm', 100, 'ref'), k1); // restart
      expect(await b.keyFor('u2', 'm', 100, 'ref'), isNot(k1)); // other user
      expect(await b.keyFor('u1', 'm2', 100, 'ref'), isNot(k1)); // other shop
      expect(await b.keyFor('u1', 'm', 100, 'ref'), k1); // untouched by others
      expect(k1.length, inInclusiveRange(8, 64));
      await expectLater(
        b.keyFor(null, 'm', 1, null),
        throwsA(isA<TopupKeyStoreException>()),
      );
      await expectLater(
        b.keyFor('u1', '', 1, null),
        throwsA(isA<TopupKeyStoreException>()),
      );
      t = t.add(const Duration(hours: 25));
      expect(await b.keyFor('u1', 'm', 100, 'ref'), isNot(k1));
      await b.clear('u1', 'm');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().where((k) => k.contains('u1')), isEmpty);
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
    expect(parseWalletAmount('1,000'), 1000);
    expect(parseWalletAmount('١٬٠٠٠'), 1000);
    expect(parseWalletAmount('1,000,000'), 1000000);
    expect(parseWalletAmount('12,345'), isNull);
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

  test('every account the platform lists is shown, whatever its method', () {
    const accounts = [
      PlatformAccount(method: 'instapay', name: '', identifier: 'a@b'),
      PlatformAccount(method: 'vodafone_cash', name: '', identifier: '0101'),
      PlatformAccount(method: 'bank_transfer', name: '', identifier: 'EG38'),
      PlatformAccount(method: 'other', name: 'محفظة الشركة', identifier: '555'),
      PlatformAccount(method: 'instapay', name: '', identifier: ''),
    ];
    final shown = visiblePlatformAccounts(accounts);
    expect(shown.map((a) => a.method).toList(), [
      'instapay',
      'vodafone_cash',
      'bank_transfer',
      'other',
    ]);
  });

  test(
    'an unknown method is named by the platform, never by a guess',
    () async {
      final l = await AppLocalizations.delegate.load(const Locale('ar'));
      PlatformAccount acc(String method, String name) =>
          PlatformAccount(method: method, name: name, identifier: 'x');
      expect(platformAccountLabel(acc('bank_transfer', ''), l), l.bankTransfer);
      expect(
        platformAccountLabel(acc('instapay', ''), l),
        l.walletAccountInstapay,
      );
      expect(
        platformAccountLabel(acc('vodafone_cash', ''), l),
        l.walletAccountVodafone,
      );
      expect(
        platformAccountLabel(acc('other', 'محفظة الشركة'), l),
        'محفظة الشركة',
      );
      expect(platformAccountLabel(acc('other', ''), l), 'other');
    },
  );

  // OrderTrackingPage embeds OrderTransferFlow to choose between the direct
  // transfer card and the legacy payments card. When that context read failed,
  // the flow rendered the bare sentence "This action could not be completed.
  // Refresh and try again." with a Retry button, loose in the page under an
  // order that had loaded fine - no label, nothing saying which part failed, so
  // a working order read as a broken one. The failure is real and the flow is
  // right to fail closed; what was wrong is that it did not say what failed.
  group('OrderTransferFlow says which part failed', () {
    Widget flow(DirectPaymentsApi api) => directTestApp(
      const Scaffold(
        body: OrderTransferFlow(
          orderId: 'ord-1',
          actor: DirectActor.customer,
          legacy: Text('legacy payments card'),
        ),
      ),
      api,
      locale: 'en',
    );

    testWidgets('a loaded order with a loaded context shows no error', (
      tester,
    ) async {
      final api = DirectPaymentsApi(
        userId: () => 'u1',
        call: (name, params) async => {
          'ok': true,
          'direct': false,
          'methods': <Map<String, dynamic>>[],
        },
      );
      await tester.pumpWidget(flow(api));
      await tester.pumpAndSettle();
      expect(find.text('legacy payments card'), findsOneWidget);
      expect(
        find.text('This action could not be completed. Refresh and try again.'),
        findsNothing,
      );
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('a failed context read is labelled, not loose', (tester) async {
      final api = DirectPaymentsApi(
        userId: () => 'u1',
        call: (name, params) async => throw Exception('offline'),
      );
      await tester.pumpWidget(flow(api));
      await tester.pumpAndSettle();
      expect(
        find.text('This action could not be completed. Refresh and try again.'),
        findsOneWidget,
      );
      // The label is the whole point: the customer has to know that the
      // payment method section is what could not be read.
      expect(find.text('Payment method'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      // It still fails closed - the legacy form must not appear on a failed
      // read, or two transfer flows could be offered at once.
      expect(find.text('legacy payments card'), findsNothing);
    });
  });
}
