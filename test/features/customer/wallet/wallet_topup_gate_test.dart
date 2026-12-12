import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_balance.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_transaction.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_topup_page.dart';
import 'package:delwaqty/features/customer/wallet/wallet_flags.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The top-up entry is a door to money the app cannot spend.
///
/// Nothing in the app debits a wallet balance (`wallet_pay` has no call site
/// and checkout is cash-only), so a customer who tops up sends real money by
/// InstaPay or Vodafone Cash and the credit lands where no screen can use it.
/// These tests pin both branches: the default hides every way in, and the flag
/// turned on puts the entry back - which is what proves the flag, and not
/// something else, is what removes it.
class _FakeAuthenticatedNotifier extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(
      id: 'u1',
      email: 'c@example.com',
      createdAt: DateTime(2026, 1, 1),
    ),
  );
}

List<Override> _overrides({required bool topUpEnabled}) => [
  authStateProvider.overrideWith(_FakeAuthenticatedNotifier.new),
  walletBalanceProvider.overrideWith(
    (ref, userId) async => WalletBalance(
      id: 'w1',
      userId: userId,
      balance: 0,
      updatedAt: DateTime(2026, 1, 1),
    ),
  ),
  walletTransactionsProvider.overrideWith(
    (ref, userId) async => <WalletTransaction>[],
  ),
  topupReceiversProvider.overrideWith((ref) async => <Map<String, dynamic>>[]),
  walletTopUpEnabledProvider.overrideWith((ref) => topUpEnabled),
];

/// The empty state's illustration bounces forever, so `pumpAndSettle` never
/// returns. Pump a bounded number of frames instead: the providers resolve on
/// the first, the fades on the next two.
Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  await t.pump(const Duration(milliseconds: 400));
}

/// Pumps the wallet's real routes, so the redirect under test is the shipped
/// one.
Future<GoRouter> _pump(
  WidgetTester t, {
  required bool topUpEnabled,
  String initialLocation = '/wallet',
}) async {
  t.view.physicalSize = const Size(800, 2400);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);

  final router = GoRouter(
    initialLocation: initialLocation,
    routes: WalletModule().standaloneRoutes,
  );
  await t.pumpWidget(
    ProviderScope(
      overrides: _overrides(topUpEnabled: topUpEnabled),
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        routerConfig: router,
      ),
    ),
  );
  await _settle(t);
  return router;
}

void main() {
  setUp(() {
    // The shipped value; a test that flips it says so out loud.
    expect(kWalletTopUpEnabled, isFalse);
  });

  testWidgets('flag off: the top-up tile is not drawn at all', (t) async {
    await _pump(t, topUpEnabled: false);

    // The wallet itself is still there: balance and the history tile.
    expect(find.text('Available Balance'), findsOneWidget);
    expect(find.text('Transactions'), findsOneWidget);

    // Absent, not disabled: no tile, no label, no methods hint, nothing to tap.
    expect(find.byKey(const Key('wallet_topup_tile')), findsNothing);
    expect(find.text('Top Up'), findsNothing);
    expect(find.textContaining('InstaPay'), findsNothing);
  });

  testWidgets('flag off: the transactions screen says the same true thing', (
    t,
  ) async {
    await _pump(
      t,
      topUpEnabled: false,
      initialLocation: '/wallet/transactions',
    );

    expect(find.text('No transactions yet'), findsOneWidget);
    expect(find.text('Your wallet has no activity yet.'), findsOneWidget);
    expect(find.text('Top up your wallet to get started'), findsNothing);
    expect(find.text('Top Up'), findsNothing);
  });

  testWidgets('flag on: the transactions screen invites the top-up again', (
    t,
  ) async {
    await _pump(t, topUpEnabled: true, initialLocation: '/wallet/transactions');

    expect(find.text('Top up your wallet to get started'), findsOneWidget);
    expect(find.text('Your wallet has no activity yet.'), findsNothing);
  });

  testWidgets('flag off: the empty state offers no top-up button', (t) async {
    await _pump(t, topUpEnabled: false);

    expect(find.text('No transactions yet'), findsOneWidget);
    expect(find.text('Top Up'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);

    // The line under it says only what is true: no invitation to top up a
    // wallet that has no door to put money in.
    expect(find.text('Your wallet has no activity yet.'), findsOneWidget);
    expect(find.text('Top up your wallet to get started'), findsNothing);
  });

  testWidgets('flag off: a /wallet/topup link lands on the wallet', (t) async {
    await _pump(t, topUpEnabled: false, initialLocation: '/wallet/topup');

    expect(find.byType(WalletTopUpPage), findsNothing);
    expect(find.text('Available Balance'), findsOneWidget);
    expect(find.byKey(const Key('wallet_topup_tile')), findsNothing);
  });

  // Negative controls. The same three checks with the flag on must find the
  // entry; if they passed while it was off, the flag would not be what hides
  // it.
  testWidgets('flag on: the tile is drawn and opens the top-up page', (
    t,
  ) async {
    await _pump(t, topUpEnabled: true);

    expect(find.byKey(const Key('wallet_topup_tile')), findsOneWidget);
    expect(find.textContaining('InstaPay'), findsOneWidget);

    await t.tap(find.byKey(const Key('wallet_topup_tile')));
    await _settle(t);
    expect(find.byType(WalletTopUpPage), findsOneWidget);
  });

  testWidgets('flag on: the empty state carries the top-up button', (t) async {
    await _pump(t, topUpEnabled: true);

    // The tile and the empty state's button both carry the label, so count the
    // button rather than the text.
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.text('Top Up'), findsNWidgets(2));

    // With the door open, the invitation is true again.
    expect(find.text('Top up your wallet to get started'), findsOneWidget);
    expect(find.text('Your wallet has no activity yet.'), findsNothing);
  });

  testWidgets('flag on: a /wallet/topup link opens the top-up page', (t) async {
    await _pump(t, topUpEnabled: true, initialLocation: '/wallet/topup');

    expect(find.byType(WalletTopUpPage), findsOneWidget);
  });

  // The entry the review could only reason about: a push, the way a
  // notification resolves a path, rather than the router's first location.
  testWidgets('flag off: a runtime push to /wallet/topup lands on the wallet', (
    t,
  ) async {
    final router = await _pump(t, topUpEnabled: false);

    router.push('/wallet/topup');
    await _settle(t);

    expect(find.byType(WalletTopUpPage), findsNothing);
    expect(find.text('Available Balance'), findsOneWidget);
  });

  testWidgets('flag on: the same runtime push opens the top-up page', (
    t,
  ) async {
    final router = await _pump(t, topUpEnabled: true);

    router.push('/wallet/topup');
    await _settle(t);

    expect(find.byType(WalletTopUpPage), findsOneWidget);
  });
}
