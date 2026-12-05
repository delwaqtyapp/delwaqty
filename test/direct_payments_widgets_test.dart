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

  /// One row exactly as the two 833 read RPCs return it. Both are TABLE
  /// functions, so a reply is a List of rows, and every derived value (state,
  /// minutes left, order reference) is the server's, never the phone's.
  Map<String, dynamic> obligation({
    required String id,
    required String state,
    int minutes = 30,
    String? ref = 'ABCD1234',
    String? name = 'Alpha',
    String nameKey = 'captain_name',
    num amount = 20,
    String status = 'open',
    String owedTo = 'merchant',
    String? captainName,
    String? extensionRequestedAt,
  }) => {
    'obligation_id': id,
    'order_id': ref == null ? null : 'o-$id',
    'order_ref': ref,
    nameKey: name,
    if (captainName != null) 'captain_name': captainName,
    'amount': amount,
    'currency': 'EGP',
    'kind': 'delivery_fee',
    'owed_to': owedTo,
    'status': status,
    'state': state,
    'due_at': '2026-12-05T18:00:00Z',
    'minutes_until_due': minutes,
    'driver_confirmed_at': null,
    'merchant_confirmed_at': null,
    'extension_requested_at': extensionRequestedAt,
  };

  Widget section({
    Key? key,
    String? merchantId,
    HandoffRole role = HandoffRole.merchant,
  }) => Scaffold(
    body: SingleChildScrollView(
      child: PendingHandoffsSection(
        key: key,
        merchantId: merchantId,
        role: role,
      ),
    ),
  );

  testWidgets(
    'the shop list renders the server states and only its own buttons',
    (tester) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DirectPaymentsApi(
        call: (name, params) async => [
          obligation(id: '1', state: 'awaiting_handover', ref: 'AAAA0001'),
          obligation(
            id: '2',
            state: 'awaiting_merchant',
            ref: 'BBBB0002',
            minutes: 10,
            name: 'Beta',
          ),
          obligation(
            id: '3',
            state: 'overdue_captain',
            ref: 'CCCC0003',
            minutes: -20,
            name: 'Gamma',
          ),
          obligation(
            id: '4',
            state: 'overdue_merchant',
            ref: 'DDDD0004',
            minutes: -5,
            name: 'Delta',
          ),
          obligation(
            id: '5',
            state: 'disputed',
            ref: 'EEEE0005',
            status: 'disputed',
            minutes: 0,
            name: 'Epsilon',
          ),
          obligation(
            id: '6',
            state: 'awaiting_handover',
            ref: 'FFFF0006',
            name: 'Zeta',
            extensionRequestedAt: '2026-12-05T17:00:00Z',
          ),
        ],
      );
      await tester.pumpWidget(
        directTestApp(section(merchantId: 'm1'), api, locale: 'en'),
      );
      await tester.pumpAndSettle();
      // Wording follows the server's state; nothing is derived from the clock.
      expect(
        find.text('The captain has not handed the cash over yet.'),
        findsNWidgets(2),
      );
      expect(find.text('Did you receive the cash?'), findsOneWidget);
      expect(find.text('The captain is late.'), findsOneWidget);
      expect(
        find.text(
          'Waiting for your confirmation. The captain handed the cash over.',
        ),
        findsOneWidget,
      );
      expect(find.text('Under review'), findsOneWidget);
      // minutes_until_due straight from the server, negative when late.
      expect(find.text('30 minutes left'), findsNWidgets(2));
      expect(find.text('20 minutes overdue'), findsOneWidget);
      expect(find.text('5 minutes overdue'), findsOneWidget);
      expect(find.text('The captain asked for more time.'), findsOneWidget);
      // The shop has work to do in exactly two states.
      expect(
        find.widgetWithText(FilledButton, 'I received it'),
        findsNWidgets(2),
      );
      // One hour more is the shop's call, and only for a late captain.
      expect(find.widgetWithText(TextButton, 'Add an hour'), findsOneWidget);
      // The complaint is the captain's, never the shop's.
      expect(find.text('Report a problem'), findsNothing);
      expect(find.text('Past due'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the captain list offers the handover and complaint where allowed',
    (tester) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DirectPaymentsApi(
        call: (name, params) async => [
          obligation(
            id: '1',
            state: 'awaiting_handover',
            ref: 'AAAA0001',
            nameKey: 'merchant_name',
            name: 'Alpha Mart',
            minutes: 45,
          ),
          obligation(
            id: '2',
            state: 'overdue_captain',
            ref: 'BBBB0002',
            nameKey: 'merchant_name',
            name: 'Beta Mart',
            minutes: -30,
          ),
          obligation(
            id: '3',
            state: 'overdue_merchant',
            ref: 'CCCC0003',
            nameKey: 'merchant_name',
            name: 'Gamma Mart',
            minutes: -10,
          ),
          obligation(
            id: '4',
            state: 'disputed',
            ref: 'DDDD0004',
            status: 'disputed',
            nameKey: 'merchant_name',
            name: 'Delta Mart',
            minutes: 5,
          ),
          obligation(
            id: '5',
            state: 'awaiting_merchant',
            ref: 'EEEE0005',
            nameKey: 'merchant_name',
            name: 'Epsilon Mart',
            minutes: 20,
          ),
        ],
      );
      await tester.pumpWidget(
        directTestApp(section(role: HandoffRole.captain), api, locale: 'en'),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('You are holding cash. Hand it to the shop.'),
        findsOneWidget,
      );
      expect(find.text('Past due'), findsOneWidget);
      // The shop's silence is worded as the shop's, never as the captain's fault.
      expect(
        find.text('The shop has not confirmed receipt yet.'),
        findsOneWidget,
      );
      expect(find.text('The captain is late.'), findsNothing);
      expect(find.text('Under review'), findsOneWidget);
      // The shop's delay is not painted as his failure: attention colour, not
      // the error colour, no bold, and the late line names the shop instead of
      // telling him his own deadline has passed.
      final shopDelay = tester.widget<Text>(
        find.text('The shop has not confirmed receipt yet.'),
      );
      expect(
        shopDelay.style?.color,
        isNot(AppTheme.lightTheme().colorScheme.error),
      );
      expect(shopDelay.style?.fontWeight, isNot(FontWeight.w700));
      expect(
        find.text('The shop is 10 minutes late confirming receipt'),
        findsOneWidget,
      );
      expect(find.text('10 minutes overdue'), findsNothing);
      // His own lateness still reads as his.
      final ownLate = tester.widget<Text>(find.text('Past due'));
      expect(ownLate.style?.color, AppTheme.lightTheme().colorScheme.error);
      expect(
        find.widgetWithText(FilledButton, 'I handed the cash to the shop'),
        findsNWidgets(2),
      );
      // Late: he can ask the shop for more time, and file the complaint. The
      // complaint is filed only before he confirms, so not on overdue_merchant.
      expect(
        find.widgetWithText(TextButton, 'Ask for more time'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(TextButton, 'Open a complaint'),
        findsOneWidget,
      );
      // Once he has handed the cash over, asking for a code is the one thing
      // he can still do: the two merchant-pending states are never a dead end.
      expect(
        find.widgetWithText(TextButton, 'Request a code'),
        findsNWidgets(2),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the captain asks for a code and for time by obligation id', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sent = <String, Object?>{};
    final api = DirectPaymentsApi(
      call: (name, params) async {
        if (name == 'driver_request_remittance_code' ||
            name == 'driver_request_remittance_extension') {
          sent[name] = params;
          return {'ok': true};
        }
        return [
          // A ride obligation has no order, so there is nothing to confirm;
          // asking for a code is keyed by the obligation and still works.
          obligation(
            id: 'ride-1',
            state: 'overdue_merchant',
            ref: null,
            minutes: -15,
          ),
          obligation(id: 'obl-2', state: 'overdue_captain', minutes: -5),
        ];
      },
    );
    await tester.pumpWidget(
      directTestApp(section(role: HandoffRole.captain), api, locale: 'en'),
    );
    await tester.pumpAndSettle();
    // Two rows, one handover button: the ride obligation has no order, so it
    // stays read-only for the confirm and only the order row offers it.
    expect(
      find.widgetWithText(FilledButton, 'I handed the cash to the shop'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Request a code').first);
    await tester.pumpAndSettle();
    expect(sent['driver_request_remittance_code'], {
      'p_obligation_id': 'ride-1',
    });
    await tester.tap(find.widgetWithText(TextButton, 'Ask for more time'));
    await tester.pumpAndSettle();
    expect(sent['driver_request_remittance_extension'], {
      'p_obligation_id': 'obl-2',
    });
    expect(find.text('Request sent to the shop'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a confirmed row leaves the card; a platform row says so', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DirectPaymentsApi(
      call: (name, params) async => [
        // The shop already confirmed: the money is settled, so the row is done
        // even though its status is still 'open' until 833 settles it.
        obligation(id: 'done', state: 'confirmed', ref: 'DONE0001'),
        obligation(
          id: 'plat',
          state: 'awaiting_handover',
          ref: 'PLAT0002',
          nameKey: 'merchant_name',
          name: null,
          amount: 12,
          owedTo: 'platform',
        ),
      ],
    );
    await tester.pumpWidget(
      directTestApp(section(role: HandoffRole.captain), api, locale: 'en'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('DONE0001'), findsNothing);
    // Commission is owed to the platform, not to a shop with no name.
    expect(find.text('Due to the platform'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each side shows the other party, never its own name', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A row that carries both names: the captain's card must show the shop's.
    final api = DirectPaymentsApi(
      call: (name, params) async => [
        obligation(
          id: '1',
          state: 'awaiting_handover',
          nameKey: 'merchant_name',
          name: 'Alpha Mart',
          captainName: 'Kareem',
        ),
      ],
    );
    await tester.pumpWidget(
      directTestApp(section(role: HandoffRole.captain), api, locale: 'en'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Alpha Mart'), findsOneWidget);
    expect(find.text('Kareem'), findsNothing);

    // A new key builds a new section, so the shop's read actually happens.
    await tester.pumpWidget(
      directTestApp(
        section(key: const ValueKey('shop'), merchantId: 'm1'),
        api,
        locale: 'en',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Kareem'), findsOneWidget);
    expect(find.text('Alpha Mart'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty list renders nothing at all on both sides', (
    tester,
  ) async {
    final calls = <String>[];
    final api = DirectPaymentsApi(
      call: (name, params) async {
        calls.add(name);
        return <Map<String, dynamic>>[];
      },
    );
    await tester.pumpWidget(
      directTestApp(section(merchantId: 'm1'), api, locale: 'en'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Card), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      directTestApp(
        section(key: UniqueKey(), role: HandoffRole.captain),
        api,
        locale: 'en',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Card), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
    expect(calls, [
      'merchant_list_open_obligations',
      'captain_open_obligations',
    ]);
  });

  testWidgets('a row with no captain name or order reference shows fallbacks', (
    tester,
  ) async {
    final api = DirectPaymentsApi(
      call: (name, params) async => [
        obligation(
          id: '1',
          state: 'awaiting_merchant',
          name: null,
          ref: null,
          minutes: 12,
        ),
      ],
    );
    await tester.pumpWidget(
      directTestApp(section(merchantId: 'm1'), api, locale: 'en'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Captain'), findsOneWidget);
    expect(find.textContaining('Order'), findsOneWidget);
    expect(find.text('12 minutes left'), findsOneWidget);
    // A ride obligation has no order to confirm, so no button is offered.
    expect(find.widgetWithText(FilledButton, 'I received it'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a shop that is not the caller\'s is an error, not an empty list',
    (tester) async {
      final api = DirectPaymentsApi(
        call: (name, params) async =>
            throw Exception('PostgrestException(message: not_authorized)'),
      );
      await tester.pumpWidget(
        directTestApp(section(merchantId: 'other'), api, locale: 'en'),
      );
      await tester.pumpAndSettle();
      expect(find.text("You cannot see this shop's cash."), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.byType(Card), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a server that predates 833 fails loudly, never as empty', (
    tester,
  ) async {
    final api = DirectPaymentsApi(
      call: (name, params) async => {'ok': false, 'code': 'INVALID_RESPONSE'},
    );
    await tester.pumpWidget(
      directTestApp(section(merchantId: 'm1'), api, locale: 'en'),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('This action could not be completed. Refresh and try again.'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the shop read carries the page\'s shop id, or none at all', (
    tester,
  ) async {
    final params = <Map<String, dynamic>>[];
    final api = DirectPaymentsApi(
      call: (name, params_) async {
        params.add(params_);
        return <Map<String, dynamic>>[];
      },
    );
    await tester.pumpWidget(
      directTestApp(section(merchantId: 'm1'), api, locale: 'en'),
    );
    await tester.pumpAndSettle();
    expect(params.single, {'p_merchant_id': 'm1'});
    await tester.pumpWidget(
      directTestApp(section(key: UniqueKey()), api, locale: 'en'),
    );
    await tester.pumpAndSettle();
    // No page scope: the server resolves the caller's own shop.
    expect(params.last, {'p_merchant_id': null});
    expect(tester.takeException(), isNull);
  });

  testWidgets('handoff load failure shows a retry line, not an empty list', (
    tester,
  ) async {
    var fail = true;
    final api = DirectPaymentsApi(
      call: (name, params) async {
        if (fail) throw Exception('offline');
        return [obligation(id: '1', state: 'awaiting_handover')];
      },
    );
    await tester.pumpWidget(
      directTestApp(section(merchantId: 'm1'), api, locale: 'en'),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Could not load the cash you are waiting on.'),
      findsOneWidget,
    );
    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not load the cash you are waiting on.'),
      findsNothing,
    );
    expect(find.textContaining('ABCD1234'), findsOneWidget);
  });

  testWidgets('the shop confirm names the row, then sends confirm_handoff', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    Object? confirmed;
    final api = DirectPaymentsApi(
      call: (name, params) async {
        calls.add(name);
        if (name == 'confirm_handoff') {
          confirmed = params;
          return {'ok': true};
        }
        return [obligation(id: '1', state: 'awaiting_merchant')];
      },
    );
    await tester.pumpWidget(
      directTestApp(section(merchantId: 'm1'), api, locale: 'en'),
    );
    await tester.pumpAndSettle();
    // Cancel sends nothing.
    await tester.tap(find.widgetWithText(FilledButton, 'I received it'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ABCD1234'), findsNWidgets(2));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, isNot(contains('confirm_handoff')));
    // Confirm sends the order id the server gave us.
    await tester.tap(find.widgetWithText(FilledButton, 'I received it'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(confirmed, {'p_order_id': 'o-1'});
    expect(find.text('Saved'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a refused confirm shows the reason and reloads the row', (
    tester,
  ) async {
    var loads = 0;
    final api = DirectPaymentsApi(
      call: (name, params) async {
        if (name == 'confirm_handoff') {
          return {'ok': false, 'code': 'INVALID_STATE'};
        }
        loads++;
        return [obligation(id: '1', state: 'awaiting_merchant')];
      },
    );
    await tester.pumpWidget(
      directTestApp(section(merchantId: 'm1'), api, locale: 'en'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'I received it'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('already changed'), findsOneWidget);
    expect(loads, 2);
    expect(find.text('Saved'), findsNothing);
  });

  testWidgets('the captain complaint validates the reason and sends it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    Object? complaint;
    final api = DirectPaymentsApi(
      call: (name, params) async {
        calls.add(name);
        if (name == 'driver_file_handoff_complaint') {
          complaint = params;
          return {'ok': true};
        }
        return [obligation(id: '1', state: 'overdue_captain')];
      },
    );
    await tester.pumpWidget(
      directTestApp(section(role: HandoffRole.captain), api, locale: 'en'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Open a complaint'));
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
    expect(complaint, {'p_order_id': 'o-1', 'p_reason': 'not paid'});
    expect(find.text('Report sent to the platform.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the shop grants an hour by obligation id, and a refusal is not a success',
    (tester) async {
      var refuse = true;
      Object? granted;
      var loads = 0;
      final api = DirectPaymentsApi(
        call: (name, params) async {
          if (name == 'merchant_grant_remittance_extension') {
            granted = params;
            if (refuse) return {'ok': false, 'code': 'INVALID_STATE'};
            return {'ok': true};
          }
          loads++;
          return [obligation(id: 'obl-1', state: 'overdue_captain')];
        },
      );
      await tester.pumpWidget(
        directTestApp(section(merchantId: 'm1'), api, locale: 'en'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Add an hour'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(granted, {'p_obligation_id': 'obl-1'});
      // The server refused: the user must not read "One hour added".
      expect(find.text('One hour added'), findsNothing);
      expect(find.textContaining('already changed'), findsOneWidget);
      expect(loads, 2);
      refuse = false;
      // The refusal snackbar holds the slot for four seconds.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Add an hour'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('One hour added'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'overlapping reloads: an older response never overwrites a newer one',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final releases = <void Function(Object?)>[];
      var n = 0;
      final key = GlobalKey<PendingHandoffsSectionState>();
      final api = DirectPaymentsApi(
        userId: () => 'u1',
        call: (name, params) {
          n++;
          final c = Completer<Object?>();
          releases.add(c.complete);
          return c.future;
        },
      );
      await tester.pumpWidget(
        directTestApp(
          Scaffold(
            body: SingleChildScrollView(
              child: PendingHandoffsSection(
                key: key,
                merchantId: 'm1',
                role: HandoffRole.merchant,
              ),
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
      releases[1]([
        obligation(id: 'new', state: 'awaiting_handover', ref: 'NEW22222'),
      ]);
      await tester.pumpAndSettle();
      releases[0]([
        obligation(id: 'old', state: 'awaiting_handover', ref: 'OLD11111'),
      ]);
      await tester.pumpAndSettle();
      expect(find.textContaining('NEW22222'), findsOneWidget);
      expect(find.textContaining('OLD11111'), findsNothing);
      expect(n, 2);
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
    final releases = <void Function(Object?)>[];
    final api = DirectPaymentsApi(
      userId: () => uid,
      call: (name, params) {
        final c = Completer<Object?>();
        releases.add(c.complete);
        return c.future;
      },
    );
    await tester.pumpWidget(
      directTestApp(section(merchantId: 'm1'), api, locale: 'en'),
    );
    await tester.pump();
    releases[0]([
      obligation(id: '1', state: 'awaiting_handover', ref: 'STALE999'),
    ]);
    await tester.pumpAndSettle();
    expect(find.textContaining('STALE999'), findsOneWidget);
    // The account changes (in the app this rebuilds the page): the stale rows
    // disappear without waiting for the new account's load, which returns none.
    uid = 'u2';
    await tester.pumpWidget(
      directTestApp(section(merchantId: 'm1'), api, locale: 'en'),
    );
    await tester.pump();
    expect(find.textContaining('STALE999'), findsNothing);
    releases[1](<Map<String, dynamic>>[]);
    await tester.pumpAndSettle();
    expect(find.textContaining('STALE999'), findsNothing);
    expect(find.byType(Card), findsNothing);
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
          if (name == 'merchant_list_open_obligations') {
            return <Map<String, dynamic>>[];
          }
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
        if (name == 'merchant_list_open_obligations') {
          return <Map<String, dynamic>>[];
        }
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
          if (name == 'merchant_list_open_obligations') {
            return <Map<String, dynamic>>[];
          }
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
