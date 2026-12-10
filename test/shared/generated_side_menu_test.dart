import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/module/feature_registry.dart';
import 'package:delwaqty/customer/module_registry.dart';

void main() {
  setUpAll(() {
    registerAllModules();
  });

  test('glass side menu registers all customer feature entries', () {
    final ids = FeatureRegistry.instance.allDrawerEntries
        .map((e) => e.id)
        .toList();

    expect(
      ids,
      containsAll([
        'services',
        'notifications',
        'profile',
        'orders',
        'my-complaints',
        'rewards',
      ]),
    );
    // 911: the customer wallet is closed, so the drawer no longer carries it.
    // Pinned rather than deleted: the entry cannot come back unnoticed.
    expect(ids, isNot(contains('wallet')));
    expect(ids, isNot(contains('search')));
    expect(ids, isNot(contains('home')));
  });
}
