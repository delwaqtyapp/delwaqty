import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_topup_page.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Widget _app(List<Map<String, dynamic>> receivers, {String loc = 'en'}) =>
    ProviderScope(
      overrides: [topupReceiversProvider.overrideWith((_) async => receivers)],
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

  testWidgets('cash is not offered, and a real method asks for proof', (
    t,
  ) async {
    t.view.physicalSize = const Size(800, 2000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(_app([_insta]));
    await t.pumpAndSettle();
    // 911: a cash top-up credits a wallet with no money behind it and the
    // server refuses it on both RPCs, so the method is gone from the page.
    expect(find.text('Cash on Delivery'), findsNothing);
    expect(find.text('InstaPay'), findsOneWidget);
    expect(find.text('Vodafone Cash'), findsOneWidget);
    // A real method still asks for the receiver, the reference and the proof:
    // that is what makes the credit provable.
    expect(find.text('delwaqty@instapay'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });
}
