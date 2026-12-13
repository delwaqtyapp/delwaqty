import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_module.dart';
import 'package:delwaqty/features/customer/wallet/presentation/pages/wallet_page.dart';
import 'package:delwaqty/features/customer/wallet/wallet_module.dart';
import 'package:delwaqty/features/platform_features/data/platform_features_repository.dart';
import 'package:delwaqty/features/platform_features/presentation/platform_feature_gate.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The customer wallet was removed from the product on 2026-12-06 (cash on
/// delivery only) and the removal never reached the tree: the drawer entry was
/// unconditional, /wallet resolved, and the top-up page's confirm button had no
/// condition around it. The switch is what closes it now.
///
/// What these cases prove, and what they do not: they prove the entry is not
/// offered and the route does not render the wallet while the switch is off,
/// and that the same mechanism shows the child when the switch is on. They do
/// not run the app or reach a server - the switch is overridden here.
PlatformFeature _feature({required bool enabled}) => PlatformFeature(
  key: WalletModule.featureKeyName,
  enabled: enabled,
  title: 'Customer wallet',
  summary: '',
  onEffect: '',
  offEffect: '',
  isMoney: true,
);

List<Override> _switch({required bool enabled}) => [
  platformFeaturesProvider.overrideWith((ref) async => [_feature(enabled: enabled)]),
];

Widget _routerApp(List<Override> overrides) => ProviderScope(
  overrides: overrides,
  child: MaterialApp.router(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    routerConfig: GoRouter(
      initialLocation: '/wallet',
      routes: WalletModule().standaloneRoutes,
    ),
  ),
);

DrawerEntry _plain(String id) => DrawerEntry(
  id: id,
  label: (ctx) => id,
  icon: Icons.circle,
  onTap: (ctx, ref) {},
);

void main() {
  test('the wallet drawer entry carries the switch key', () {
    final entries = WalletModule().drawerEntries;
    expect(entries, hasLength(1));
    expect(entries.single.featureKey, WalletModule.featureKeyName);
  });

  test('a switched-off feature offers no entry, and an entry with no key is '
      'still offered', () {
    final entries = [...WalletModule().drawerEntries, _plain('rewards')];

    final off = drawerEntriesFor(entries, (key) => false);
    expect(off.map((e) => e.id), ['rewards']);

    final on = drawerEntriesFor(entries, (key) => true);
    expect(on.map((e) => e.id), ['wallet', 'rewards']);
  });

  testWidgets('with the switch off the wallet route renders no wallet', (
    t,
  ) async {
    await t.pumpWidget(_routerApp(_switch(enabled: false)));
    await t.pumpAndSettle();
    expect(find.byType(WalletPage), findsNothing);
  });

  testWidgets('with the switch on the same gate shows its child', (t) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: _switch(enabled: true),
        child: const MaterialApp(
          home: PlatformFeatureGate(
            featureKey: WalletModule.featureKeyName,
            child: Text('wallet-screen'),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('wallet-screen'), findsOneWidget);
  });

  testWidgets('with the switch off the same gate shows nothing', (t) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: _switch(enabled: false),
        child: const MaterialApp(
          home: PlatformFeatureGate(
            featureKey: WalletModule.featureKeyName,
            child: Text('wallet-screen'),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('wallet-screen'), findsNothing);
  });

  testWidgets('an unreadable switch closes the wallet rather than opening it', (
    t,
  ) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          platformFeaturesProvider.overrideWith((ref) async => <PlatformFeature>[]),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          routerConfig: GoRouter(
            initialLocation: '/wallet',
            routes: WalletModule().standaloneRoutes,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(WalletPage), findsNothing);
  });
}
