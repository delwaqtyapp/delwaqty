import 'dart:convert';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/driver/data/datasources/remote/supabase_driver_platform_data_source.dart';
import 'package:delwaqty/features/driver/domain/entities/driver_performance.dart';
import 'package:delwaqty/features/driver/domain/entities/driver_wallet_summary.dart';
import 'package:delwaqty/features/driver/presentation/pages/driver_dashboard_page.dart';
import 'package:delwaqty/features/provider/merchant/data/direct_payments_api.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_wallet_page.dart';
import 'package:delwaqty/shared/widgets/readable_fit_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers/golden_harness.dart';

/// One seeded account, the same one the pgTAP file seeds
/// (supabase/tests/851_wallet_app_sources_test.sql), so the two files tell one
/// story instead of two: the captain's earnings rows sum to 43.95, the cash
/// fare of 15 is in his hand and not withdrawable, the compensation of 15
/// counts, and he owes 1.05 of commission. get_driver_performance.balance is
/// therefore 28.95 while 851's available is 27.90. The card must show 27.90.
const _oldCaptainNumber = 28.95;
const _viewAvailable = 27.90;
const _captainDues = 1.05;

/// A captain with period earnings on his card: the zero guards below watch the
/// headline, and a period tile reading 0.00 is a true statement about an
/// account with no rides, not the bug those tests exist for.
const _earnedPerformance = DriverPerformance(
  totalTrips: 2,
  completedTrips: 2,
  cancelledTrips: 0,
  rating: 4.8,
  acceptanceRate: 100,
  cancellationRate: 0,
  todayRides: 2,
  todayEarnings: 12.5,
  weekEarnings: 40,
  monthEarnings: 155.75,
  balance: 0,
  bonusBalance: 0,
  incentiveBalance: 0,
  pendingWithdrawals: 0,
);

class MockHttpClient extends Mock implements http.Client {}

Widget _app(Widget home, {String locale = 'en'}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  locale: Locale(locale),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: AppTheme.lightTheme(),
  home: home,
);

Widget _merchantApp(
  Widget home,
  DirectPaymentsApi api, {
  String locale = 'en',
}) => ProviderScope(
  overrides: [directPaymentsApiProvider.overrideWithValue(api)],
  child: _app(home, locale: locale),
);

void main() {
  test(
    'invalidate keeps the previous value attached while it recomputes',
    () async {
      // This is what makes the pull-to-refresh safe: the dashboard invalidates the
      // wallet provider, and riverpod hands the watcher a loading value that
      // still carries the number it had, so the card never flashes the
      // placeholder for a figure it already knows.
      var calls = 0;
      final provider = FutureProvider<int>((ref) async => ++calls);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(await container.read(provider.future), 1);
      container.invalidate(provider);
      final refreshing = container.read(provider);
      expect(refreshing.isLoading, isTrue);
      expect(refreshing.hasValue, isTrue);
      expect(refreshing.value, 1);
      expect(await container.read(provider.future), 2);
    },
  );

  setUpAll(
    () => registerFallbackValue(http.Request('GET', Uri.parse('https://x'))),
  );
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('captain reads 851, not the earnings sum', () {
    late MockHttpClient httpClient;
    late SupabaseClient supabase;
    late SupabaseDriverPlatformDataSource dataSource;
    final calls = <String, Map<String, dynamic>>{};

    setUp(() {
      calls.clear();
      httpClient = MockHttpClient();
      supabase = SupabaseClient(
        'https://example.supabase.co',
        'anon-key',
        httpClient: httpClient,
      );
      dataSource = SupabaseDriverPlatformDataSource(supabase);
      when(() => httpClient.send(any())).thenAnswer((invocation) async {
        final request = invocation.positionalArguments[0] as http.Request;
        final name = request.url.pathSegments.last;
        calls[name] = Map<String, dynamic>.from(
          jsonDecode(request.body) as Map,
        );
        final body = name == 'my_wallet_summary'
            ? {
                'ok': true,
                'code': 'OK',
                'account_type': 'captain',
                'account_id': 'd1',
                'available': _viewAvailable,
                'shortfall': 0,
                'owed_to_you': _oldCaptainNumber,
                'earnings': 13.95,
                'compensations': 15,
                'dues': _captainDues,
                'prepaid_credit': 0,
                'payouts': null,
                'earnings_direct': 0,
                'cash_goods_held': 0,
                'cash_goods_due_at': null,
                'dues_known': true,
                'has_activity': true,
                'currency': 'EGP',
                'as_of': '2026-12-06T06:00:00Z',
              }
            : {
                'total_trips': 2,
                'completed_trips': 2,
                'cancelled_trips': 0,
                'rating': 4.8,
                'acceptance_rate': 100,
                'cancellation_rate': 0,
                'today_rides': 2,
                // Not 28.95: that is the balance sum this card must never
                // print, and a period total equal to it would let the
                // assertion below pass on the wrong widget.
                'today_earnings': 12.50,
                'week_earnings': 40.00,
                'month_earnings': 155.75,
                'balance': _oldCaptainNumber,
                'bonus_balance': 0,
                'incentive_balance': 0,
                'pending_withdrawals': 0,
                'currency': 'EGP',
              };
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode(body))),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: request,
        );
      });
    });

    test(
      'the wallet read is my_wallet_summary for the captain account',
      () async {
        final summary = await dataSource.getWalletSummary('d1');
        expect(calls['my_wallet_summary'], {
          'p_account_type': 'captain',
          'p_account_id': 'd1',
        });
        expect(summary.available, _viewAvailable);
        expect(summary.dues, _captainDues);
        expect(summary.owesPlatform, isTrue);
      },
    );

    test(
      'the seeded account is one where the old number is not the truth',
      () async {
        final summary = await dataSource.getWalletSummary('d1');
        final performance = await dataSource.getPerformance('d1');
        expect(performance.balance, _oldCaptainNumber);
        expect(summary.available, isNot(performance.balance));
        expect(
          summary.available,
          closeTo(performance.balance - summary.dues, 0.001),
          reason:
              'available is the withdrawable balance minus the commission owed',
        );
      },
    );

    testWidgets('the card shows the view number and the debt, never the sum', (
      tester,
    ) async {
      final summary = await dataSource.getWalletSummary('d1');
      final performance = await dataSource.getPerformance('d1');
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: DriverWalletCard(
              performance: performance,
              wallet: AsyncValue.data(summary),
            ),
          ),
        ),
      );
      expect(find.textContaining('27.90'), findsOneWidget);
      // The period totals do render, piastres and all, and none of them is the
      // balance sum.
      expect(find.textContaining('12.50'), findsWidgets);
      expect(find.textContaining('28.95'), findsNothing);
      expect(find.textContaining('You owe'), findsOneWidget);
      expect(find.textContaining('1.05'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('while the read is in flight the card is a placeholder, not a '
        'statement that the number is unavailable', (tester) async {
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: DriverWalletCard(
              performance: DriverPerformance.empty,
              wallet: AsyncValue.loading(),
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('wallet-headline-loading')),
        findsOneWidget,
      );
      expect(find.text('Not available yet'), findsNothing);
      expect(find.textContaining('You owe'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a refresh keeps the number it already showed', (tester) async {
      // Exactly what riverpod hands a watcher while an invalidated provider
      // recomputes: loading, with the previous value still attached.
      final refreshing = AsyncValue<DriverWalletSummary>.loading()
          .copyWithPrevious(
            AsyncValue.data(
              const DriverWalletSummary(
                available: _viewAvailable,
                dues: _captainDues,
                owedToYou: _oldCaptainNumber,
                earnings: 13.95,
                compensations: 15,
                duesKnown: true,
              ),
            ),
          );
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: DriverWalletCard(
              performance: DriverPerformance.empty,
              wallet: refreshing,
            ),
          ),
        ),
      );
      expect(find.textContaining('27.90'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('wallet-headline-loading')),
        findsNothing,
      );
      expect(find.text('Not available yet'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed read says the number is unavailable, never a zero', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: DriverWalletCard(
              performance: _earnedPerformance,
              wallet: AsyncValue.error(StateError('offline'), StackTrace.empty),
            ),
          ),
        ),
      );
      expect(find.text('Not available yet'), findsOneWidget);
      // Nothing in the card reads as a zero figure: the headline is unknown and
      // the period tiles carry real earnings, so a figure starting 0.00 here is
      // the headline lying. Anchored at the start so a 40.00 tile is not
      // mistaken for one.
      expect(find.textContaining(RegExp(r'^0\.00')), findsNothing);
      expect(find.textContaining('You owe'), findsNothing);
    });

    testWidgets('dues not final reads as unknown, never as nothing owed', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: DriverWalletCard(
              performance: _earnedPerformance,
              wallet: AsyncValue.data(
                const DriverWalletSummary(
                  available: null,
                  dues: 0,
                  owedToYou: 0,
                  earnings: 0,
                  compensations: 0,
                  duesKnown: false,
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Not available yet'), findsOneWidget);
      expect(find.textContaining('You owe'), findsOneWidget);
      expect(find.textContaining('Not final yet'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^0\.00')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('merchant wallet reads 851, not the commission ledger', () {
    // Shop One in the same pgTAP seed: earnings 170, a 30 compensation, and
    // 6.00 of commission owed, so 851 says available 194.00. The ledger's
    // balance_after is -6.00 and used to be printed as the wallet.
    Map<String, dynamic> summaryRow() => {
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

    Map<String, dynamic> statusRow() => {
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
      'ledger': [],
      'topups': [],
    };

    DirectPaymentsApi api() => DirectPaymentsApi(
      call: (name, params) async => switch (name) {
        'my_wallet_summary' => summaryRow(),
        'merchant_wallet_status' => statusRow(),
        'get_active_receiving_accounts' => {'ok': true, 'accounts': []},
        'merchant_list_commission_topups' => {'ok': true, 'topups': []},
        'my_pending_handoffs' => {'ok': true, 'items': []},
        _ => {'ok': true},
      },
    );

    test('the summary is asked for as the shop account and parsed', () async {
      final params = <String, dynamic>{};
      final walletApi = DirectPaymentsApi(
        call: (name, p) async {
          params.addAll(p);
          return summaryRow();
        },
      );
      final summary = await walletApi.walletSummary(merchantId: 'm1');
      expect(params, {'p_account_type': 'merchant', 'p_account_id': 'm1'});
      expect(summary.available, 194.00);
      expect(summary.earnings, 170.00);
      expect(summary.compensations, 30.00);
      expect(summary.dues, 6.00);
    });

    test('the ledger balance is not the wallet', () async {
      final wallet = await api().wallet(merchantId: 'm1');
      final summary = await api().walletSummary(merchantId: 'm1');
      expect(wallet.balance, -6.00);
      expect(summary.available, isNot(wallet.balance));
    });

    testWidgets('the page shows available, earnings, compensations and dues', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _merchantApp(const MerchantWalletPage(merchantId: 'm1'), api()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Available'), findsOneWidget);
      // The app's one money rule: a whole amount prints whole, so 194.00 is
      // "194" and a figure carrying piastres keeps them. The piastres are not
      // padded onto a whole figure, which is the owner's ruling.
      expect(find.textContaining('194'), findsOneWidget);
      expect(find.textContaining('170'), findsOneWidget);
      expect(find.textContaining('30'), findsOneWidget);
      expect(find.text('You owe'), findsOneWidget);
      expect(find.textContaining('6'), findsWidgets);
      // The old headline: the commission ledger's balance_after, printed as if
      // it were the shop's money. Money on this page is printed absolute, with
      // the ledger's own +/- drawn separately, so a signed figure can never
      // appear here.
      expect(find.textContaining('-6'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a shop whose commission is not final sees unknown, not zero', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final unknownApi = DirectPaymentsApi(
        call: (name, params) async => switch (name) {
          'my_wallet_summary' => {
            ...summaryRow(),
            'available': null,
            'shortfall': null,
            'dues': 0,
            'dues_known': false,
            'earnings': 170.00,
            'compensations': 30.00,
          },
          'merchant_wallet_status' => statusRow(),
          'get_active_receiving_accounts' => {'ok': true, 'accounts': []},
          'merchant_list_commission_topups' => {'ok': true, 'topups': []},
          'my_pending_handoffs' => {'ok': true, 'items': []},
          _ => {'ok': true},
        },
      );
      await tester.pumpWidget(
        _merchantApp(const MerchantWalletPage(merchantId: 'm1'), unknownApi),
      );
      await tester.pumpAndSettle();
      expect(find.text('Not available yet'), findsOneWidget);
      expect(find.text('You owe'), findsOneWidget);
      expect(find.text('Not final yet'), findsOneWidget);
      // No figure on the card is a zero: 170.00 and 30.00 are real, the two
      // unknowns are words.
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Text &&
              (w.data ?? '').replaceAll('\u00A0', ' ').startsWith('0.00 '),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  });

  // The pixel verdict on #1239: a money string that is allowed to wrap breaks
  // inside itself. What the verdict measured was the balance, and on this page
  // the numbers are: the balance column is 256dp wide at 320dp, so at 2x text a
  // realistic balance still fits (123456.75 is 206.7dp) and the break starts at
  // a ten-digit figure (1234567890.12 is wider than the column and rendered as
  // "1234567890." over "12 ج.م"). The transaction rows break far sooner: a
  // ledger amount of 234567.89 rendered on three lines, because ListTile's
  // title column is much narrower than the card's.
  //
  // The rule is ReadableFitText(atomic: true) - the same one SummaryRow uses
  // for the cart and the checkout summaries - so this page carries no second
  // copy of it. Scale 1 is untouched: an atomic figure that already fits is
  // painted at its own size, which the last test here measures.
  group('the wallet page at large text', () {
    setUpAll(() async {
      await loadGoldenFonts(cairoWeights: <int>[400, 500, 600, 700, 800]);
    });

    // Three figures, each distinct so a finder cannot match the wrong row: the
    // balance, one ledger entry, one commission top-up. The balance is the one
    // that is wider than its column at 320dp 2x; the row amounts break much
    // sooner than that.
    const num balance = 1234567890.12;
    const num ledgerAmount = -234567.89;
    const num topupAmount = 345678.90;

    Map<String, dynamic> summaryRow() => {
      'ok': true,
      'code': 'OK',
      'account_type': 'merchant',
      'account_id': 'm1',
      'available': balance,
      'shortfall': 0,
      'owed_to_you': 0,
      'earnings': 0,
      'compensations': 0,
      'dues': 0,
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

    Map<String, dynamic> statusRow() => {
      'ok': true,
      'merchant_id': 'm1',
      'currency': 'EGP',
      'status': {
        'state': 'open',
        'balance': 0,
        'debt': 0,
        'debt_cap': 500,
        'grace_ends_at': null,
      },
      'ledger': [
        {
          'kind': 'commission',
          'order_ref': 'ABCD1234',
          'amount': ledgerAmount,
          'balance_after': ledgerAmount,
          'created_at': '2026-12-06T06:00:00Z',
        },
      ],
      'topups': const [],
    };

    DirectPaymentsApi api() => DirectPaymentsApi(
      call: (name, params) async => switch (name) {
        'my_wallet_summary' => summaryRow(),
        'merchant_wallet_status' => statusRow(),
        'get_active_receiving_accounts' => {'ok': true, 'accounts': []},
        'merchant_list_commission_topups' => {
          'ok': true,
          'topups': [
            {
              'id': 't1',
              'amount': topupAmount,
              'status': 'pending',
              'created_at': '2026-12-06T06:00:00Z',
            },
          ],
        },
        'my_pending_handoffs' => {'ok': true, 'items': []},
        _ => {'ok': true},
      },
    );

    /// The figure as the page writes it. `amountWithCurrency` joins the amount
    /// and the symbol with a non-breaking space, so an exact match on the
    /// source text never finds it.
    Finder figure(String fragment) => find.byWidgetPredicate(
      (w) =>
          w is Text &&
          (w.data ?? '').replaceAll('\u00A0', ' ').contains(fragment),
    );

    Future<void> pump(
      WidgetTester tester, {
      required String locale,
      required double scale,
      double width = 320,
    }) async {
      setGoldenViewport(tester, size: Size(width, 2400));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [directPaymentsApiProvider.overrideWithValue(api())],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: Locale(locale),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
            home: Builder(
              builder: (BuildContext ctx) => MediaQuery(
                data: MediaQuery.of(ctx)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: const MerchantWalletPage(merchantId: 'm1'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// How many lines the paragraph behind [finder] actually renders on.
    int linesOf(WidgetTester tester, Finder finder) {
      final RenderParagraph p = tester.renderObject<RenderParagraph>(
        finder.first,
      );
      expect(
        p.didExceedMaxLines,
        isFalse,
        reason: 'the figure is truncated rather than shown in full',
      );
      final List<TextBox> boxes = p.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: p.text.toPlainText().length),
      );
      return boxes.map((TextBox b) => b.top.toStringAsFixed(0)).toSet().length;
    }

    testWidgets('the balance is one figure at 320dp Arabic 2x', (tester) async {
      await pump(tester, locale: 'ar', scale: 2);

      expect(tester.takeException(), isNull, reason: 'the page overflowed');
      final Finder money = figure('1234567890.12');
      expect(money, findsOneWidget);
      expect(
        linesOf(tester, money),
        1,
        reason:
            'the balance broke inside the figure - "1234567890." over '
            '"12 ج.م" is one number read as two',
      );
      // The currency travels with the amount it belongs to.
      expect(
        (tester.widget<Text>(money).data ?? '').replaceAll('\u00A0', ' '),
        contains('1234567890.12 '),
      );
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('the balance is one figure at 320dp English 2x', (
      tester,
    ) async {
      await pump(tester, locale: 'en', scale: 2);

      expect(tester.takeException(), isNull);
      final Finder money = figure('1234567890.12');
      expect(money, findsOneWidget);
      expect(
        linesOf(tester, money),
        1,
        reason: 'the currency code split off onto a second line',
      );
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a ledger amount and a top-up amount are one figure each', (
      tester,
    ) async {
      await pump(tester, locale: 'ar', scale: 2);

      for (final String amount in <String>['234567.89', '345678.90']) {
        final Finder money = figure(amount);
        await tester.scrollUntilVisible(
          money,
          200,
          scrollable: find
              .byWidgetPredicate((Widget w) => w is Scrollable)
              .first,
          maxScrolls: 60,
        );
        await tester.pumpAndSettle();
        expect(money, findsOneWidget);
        expect(
          linesOf(tester, money),
          1,
          reason: 'the row figure $amount broke across two lines',
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('at scale 1 the figure is painted at its own size', (
      tester,
    ) async {
      await pump(tester, locale: 'ar', scale: 1);

      final Finder money = figure('1234567890.12');
      expect(money, findsOneWidget);
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        money.first,
      );
      final Size fitted = tester.getSize(
        find
            .ancestor(of: money.first, matching: find.byType(ReadableFitText))
            .first,
      );
      // No shrink: the wrapper takes the figure's own width when it fits, so a
      // screen that had room before renders the same pixels it did.
      expect(fitted.width, closeTo(paragraph.size.width, 0.01));
      expect(linesOf(tester, money), 1);
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
