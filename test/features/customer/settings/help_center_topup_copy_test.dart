import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:delwaqty/features/customer/settings/presentation/pages/help_center_page.dart';
import 'package:delwaqty/features/customer/wallet/wallet_flags.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The help center told customers to tap a Top Up action that does not exist.
///
/// Question 4 asked how to add money to the wallet and answered with the
/// sidebar's Top Up button and a promise of instant credit - which was never
/// true of the manual review behind it. While top-up is off the question is
/// not shown at all, because its premise is an action the app does not offer.
Widget _app({required bool topUpEnabled}) => ProviderScope(
  overrides: <Override>[
    walletTopUpEnabledProvider.overrideWith((ref) => topUpEnabled),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: const HelpCenterPage(),
  ),
);

void main() {
  testWidgets('flag off: the help center does not instruct a hidden top-up', (
    t,
  ) async {
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    await t.pumpWidget(_app(topUpEnabled: false));
    await t.pump();

    expect(find.text('How to add money to wallet?'), findsNothing);
    expect(find.textContaining('tap Top Up'), findsNothing);
    // The other questions are still there: this hides one entry, not the page.
    expect(find.text('How to track my order?'), findsOneWidget);
    expect(find.text('How to contact support?'), findsOneWidget);
  });

  testWidgets('flag on: the top-up question returns with the flag', (t) async {
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    await t.pumpWidget(_app(topUpEnabled: true));
    await t.pump();

    expect(find.text('How to add money to wallet?'), findsOneWidget);
  });

  testWidgets('the ordering answer no longer offers the wallet balance', (
    t,
  ) async {
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    await t.pumpWidget(_app(topUpEnabled: false));
    await t.pump();

    // Each answer is inside a collapsed ExpansionTile, so open it first.
    await t.tap(find.text('How to place an order?'));
    await t.pumpAndSettle();

    // Checkout draws one cash tile and nothing else, so the wallet half of
    // this sentence described a payment method the app does not have.
    expect(
      find.textContaining('from your Delwaqty wallet balance'),
      findsNothing,
    );
    expect(
      find.textContaining('You pay in cash to the courier'),
      findsOneWidget,
    );
  });
}
