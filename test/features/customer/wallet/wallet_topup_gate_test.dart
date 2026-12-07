import 'dart:io';

import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_balance.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_transaction.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_page.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_topup_page.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

/// The wallet may only invite a top-up while the balance can be spent.
///
/// A top-up is real money leaving the customer: they transfer it to the
/// platform's receiving account and only then ask for it to be credited.
/// Offered while nothing in the app can spend the balance, the invitation
/// takes the money and returns nothing usable. So the wallet page, the
/// transactions page and the top-up page itself all read one flag,
/// walletSpendEnabledProvider.
///
/// These tests assert the gate in both directions - nothing offered while it
/// is off, the offer back when it is on - because an absence-only assertion
/// passes just as well when the feature has been deleted by accident.

const _uid = 'user-1';

final _user = User(
  id: _uid,
  email: 'customer@example.com',
  createdAt: DateTime(2026, 12, 1),
);

class _SignedIn extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(user: _user);
}

/// The wallet's own animations (the empty-state bounce) never settle, so the
/// tests pump fixed frames instead of pumpAndSettle.
Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

/// Either the switch is stubbed ([canSpend]) or only the server's answer is
/// ([serverSays]); with neither, the real switch runs against a test process
/// that has no Supabase, which is the "server has not shipped it" case.
List<Override> _overrides({bool? canSpend, bool? serverSays}) => [
  authStateProvider.overrideWith(_SignedIn.new),
  if (canSpend != null) walletSpendEnabledProvider.overrideWithValue(canSpend),
  if (serverSays != null)
    walletCheckoutEnabledProvider.overrideWith((_) async => serverSays == true),
  topupReceiversProvider.overrideWith(
    (_) async => const <Map<String, dynamic>>[],
  ),
  walletBalanceProvider.overrideWith(
    (ref, userId) async => WalletBalance(
      id: 'w1',
      userId: userId,
      balance: 0,
      updatedAt: DateTime(2026, 12, 1),
    ),
  ),
  walletTransactionsProvider.overrideWith(
    (ref, userId) async => <WalletTransaction>[],
  ),
];

Widget _app(Widget home, {bool? canSpend, bool? serverSays}) => ProviderScope(
  overrides: _overrides(canSpend: canSpend, serverSays: serverSays),
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: home,
  ),
);

void main() {
  late AppLocalizations l10n;

  setUp(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  testWidgets('the wallet offers no top-up while the balance cannot be spent', (
    t,
  ) async {
    await t.pumpWidget(_app(const WalletPage(), canSpend: false));
    await _settle(t);

    // The tile keeps its place and stays live. It is the only way into the
    // claim form, so an inert tile here would make claim-only mode unreachable
    // for the exact customer it exists for: one whose transfer already left
    // their phone before the gate closed.
    expect(find.text(l10n.topUp), findsNothing);
    expect(find.text(l10n.walletRecordTransfer), findsOneWidget);
    expect(find.text(l10n.topUpToGetStarted), findsNothing);
    expect(find.text(l10n.walletTopupUnavailable), findsWidgets);

    // Looks-live is not live: pin the callback itself, not the styling.
    final tile = t.widget<GestureDetector>(
      find
          .ancestor(
            of: find.text(l10n.walletRecordTransfer),
            matching: find.byType(GestureDetector),
          )
          .first,
    );
    expect(
      tile.onTap,
      isNotNull,
      reason: 'the claim entry must stay tappable while the gate is closed',
    );

    // The page still does its real job: the balance and the history stay.
    expect(find.text(l10n.availableBalance), findsOneWidget);
    expect(find.text(l10n.transactions), findsOneWidget);

    // The mirror case: with the gate open the same tile promises a top-up and
    // still carries a callback, so the two modes differ in what they say and
    // never in whether they work.
    await t.pumpWidget(_app(const WalletPage(), canSpend: true));
    await _settle(t);
    // Two "Top Up" labels when open: the quick action and the empty state.
    expect(find.text(l10n.topUp), findsWidgets);
    final openTile = t.widget<GestureDetector>(
      find
          .ancestor(
            of: find.text(l10n.topUp).first,
            matching: find.byType(GestureDetector),
          )
          .first,
    );
    expect(openTile.onTap, isNotNull);
  });

  testWidgets('the gate is live: turning spending on brings the top-up back', (
    t,
  ) async {
    await t.pumpWidget(_app(const WalletPage(), canSpend: true));
    await _settle(t);

    expect(find.text(l10n.topUp), findsWidgets);
    expect(find.text(l10n.topUpToGetStarted), findsOneWidget);
    expect(find.text(l10n.walletTopupUnavailable), findsNothing);
  });

  testWidgets('with spending off the claim stays and the destination goes', (
    t,
  ) async {
    await t.pumpWidget(_app(const WalletTopUpPage(), canSpend: false));
    await _settle(t);

    // Nothing says where to send money. The fields stay: a customer who
    // transferred before the switch closed still has to be able to record it.
    expect(find.text(l10n.topupNoReceiver), findsNothing);
    expect(find.text(l10n.walletTopupHelpNoDestination), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });

  testWidgets('with spending on the page offers a top-up again', (t) async {
    await t.pumpWidget(_app(const WalletTopUpPage(), canSpend: true));
    await _settle(t);

    expect(find.text(l10n.walletTopupHelpNoDestination), findsNothing);
    expect(find.byType(TextField), findsNWidgets(2));
    // The receivers provider answers with an empty list in this test, so the
    // page says there is no receiving account rather than showing one.
    expect(find.text(l10n.topupNoReceiver), findsOneWidget);
  });

  testWidgets('the switch follows the server answer, not a constant', (
    t,
  ) async {
    await t.pumpWidget(_app(const WalletPage(), serverSays: true));
    await _settle(t);

    expect(find.text(l10n.topUp), findsWidgets);
    expect(find.text(l10n.walletTopupUnavailable), findsNothing);
  });

  testWidgets('a server that answers no keeps every offer closed', (t) async {
    await t.pumpWidget(_app(const WalletPage(), serverSays: false));
    await _settle(t);

    expect(find.text(l10n.walletRecordTransfer), findsOneWidget);
    expect(find.text(l10n.walletTopupUnavailable), findsWidgets);
  });

  testWidgets('with no server answer at all the switch stays off', (t) async {
    // No Supabase in the test process: the RPC throws, the switch reads false,
    // and nothing is offered. Off is the direction that cannot take money.
    await t.pumpWidget(_app(const WalletPage()));
    await _settle(t);

    expect(find.text(l10n.walletRecordTransfer), findsOneWidget);
    expect(find.text(l10n.walletTopupUnavailable), findsWidgets);
  });

  test('every top-up entry point reads the one flag', () {
    final entryPoints = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.contains('/l10n/')) continue;
      if (entity.readAsStringSync().contains("'/wallet/topup'")) {
        entryPoints.add(entity.path);
      }
    }

    // A new entry point is not forbidden - it is a decision. Add it here once
    // it reads walletSpendEnabledProvider, so the two surfaces cannot drift.
    expect(entryPoints.map((p) => p.split('/').last).toSet(), {
      'wallet_page.dart',
      'checkout_page.dart',
    }, reason: 'a top-up entry point appeared or disappeared');
    for (final path in entryPoints) {
      expect(
        File(path).readAsStringSync(),
        contains('walletSpendEnabledProvider'),
        reason: '$path offers a top-up without the wallet-spend gate',
      );
    }
  });
}
