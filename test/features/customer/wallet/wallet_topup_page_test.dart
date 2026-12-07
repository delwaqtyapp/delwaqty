import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_topup_page.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Widget _app(List<Map<String, dynamic>> receivers, {String loc = 'en'}) =>
    ProviderScope(
      overrides: [
        // This suite is about the form itself, so it states the state the
        // form exists in: the balance can be spent, so a top-up may be
        // offered (walletSpendEnabledProvider).
        walletSpendEnabledProvider.overrideWithValue(true),
        topupReceiversProvider.overrideWith((_) async => receivers),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale(loc),
        home: const RepaintBoundary(
          key: ValueKey('shot'),
          child: WalletTopUpPage(),
        ),
      ),
    );

const _insta = {
  'method_type': 'instapay',
  'display_name': 'InstaPay',
  'account_name': 'Delwaqty',
  'wallet_number': 'delwaqty@instapay',
  'instructions': 'Send the exact amount, then add the reference.',
};

void main() {
  testWidgets('shows the receiver for the chosen method', (t) async {
    t.view.physicalSize = const Size(800, 2000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(_app([_insta]));
    await t.pumpAndSettle();
    expect(find.text('delwaqty@instapay'), findsOneWidget);
    expect(find.text('Delwaqty'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });

  testWidgets('empty state when the owner has not added the method', (t) async {
    t.view.physicalSize = const Size(800, 2000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(_app(const []));
    await t.pumpAndSettle();
    expect(find.textContaining('have not been added yet'), findsOneWidget);
  });

  testWidgets('cash hides receiver, reference and proof', (t) async {
    t.view.physicalSize = const Size(800, 2000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(_app([_insta]));
    await t.pumpAndSettle();
    // The label changed on this screen to "Cash handed over"; the value the
    // request carries is still 'cash'.
    await t.tap(find.text('Cash handed over'));
    await t.pumpAndSettle();
    expect(find.text('delwaqty@instapay'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
  });
}
