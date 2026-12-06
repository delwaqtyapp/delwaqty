import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/module/feature_registry.dart';
import 'package:delwaqty/customer/module_registry.dart';
import 'package:delwaqty/shared/notifications/notification_channels.dart';

/// Every full path a route can match, following nested routes.
///
/// A route's `path` is relative to its parent unless it starts with '/', so the
/// prefix has to be carried down. Route names and query strings are irrelevant
/// here: this is about which locations exist at all.
List<String> _fullPaths(List<RouteBase> routes, [String prefix = '']) {
  final out = <String>[];
  for (final route in routes) {
    if (route is! GoRoute) continue;
    final raw = route.path;
    final full = raw.startsWith('/')
        ? raw
        : '${prefix.isEmpty ? '' : prefix}/${raw.replaceAll(RegExp(r'^/+'), '')}';
    out.add(full);
    out.addAll(_fullPaths(route.routes, full));
  }
  return out;
}

/// The customer wallet is closed for the trial: paying from it is off at
/// checkout, so a wallet a customer can reach is a wallet a customer can put
/// money into and not spend. These assertions are the guard against the screen
/// coming back through a module registration, a drawer entry, a notification
/// channel or a stray push from another customer screen.
///
/// The wallet files themselves stay in the tree: the provider app keeps its own
/// /wallet route, so the module cannot be deleted.
void main() {
  setUpAll(() {
    registerAllModules();
  });

  test('the customer app registers no /wallet route', () {
    final registry = FeatureRegistry.instance;
    final paths = [
      ..._fullPaths(registry.allStandaloneRoutes),
      ..._fullPaths(registry.allShellSubRoutes),
    ];
    expect(
      paths.where((p) => p == '/wallet' || p.startsWith('/wallet/')),
      isEmpty,
      reason: 'a customer route still points at the wallet: $paths',
    );
    expect(
      registry.modules.map((m) => m.id),
      isNot(contains('wallet')),
      reason: 'WalletModule is registered in the customer app again',
    );
  });

  test('no customer drawer entry opens the wallet', () {
    expect(
      FeatureRegistry.instance.allDrawerEntries.map((e) => e.id),
      isNot(contains('wallet')),
    );
  });

  test('a /wallet deep link is not a customer notification route', () {
    expect(
      NotificationChannels.isAllowed('/wallet', context: AppContext.customer),
      isFalse,
    );
    expect(
      NotificationChannels.isAllowed(
        '/wallet/topup',
        context: AppContext.customer,
      ),
      isFalse,
    );
    // The provider app keeps the merchant wallet, so the channel stays there.
    expect(
      NotificationChannels.isAllowed('/wallet', context: AppContext.provider),
      isTrue,
    );
  });

  test('no customer screen outside the wallet feature pushes /wallet', () {
    final offenders = <String>[];
    final dir = Directory('lib/features/customer');
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.contains('/wallet/')) continue;
      if (entity.readAsStringSync().contains("'/wallet")) {
        offenders.add(entity.path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'a customer screen still navigates to /wallet: $offenders',
    );
  });
}
