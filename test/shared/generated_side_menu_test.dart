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
    // The customer wallet came off the app: no drawer entry, no route.
    expect(ids, isNot(contains('wallet')));
    expect(ids, isNot(contains('search')));
    expect(ids, isNot(contains('home')));
  });
}
