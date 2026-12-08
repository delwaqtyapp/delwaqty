import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/customer/pharmacy/pharmacy_module.dart';

void main() {
  test('off by default: no drawer row and no route to an empty directory', () {
    final module = PharmacyModule();

    expect(module.directoryEntryEnabled, isFalse);
    expect(module.drawerEntries, isEmpty);
    expect(module.standaloneRoutes, isEmpty);
  });

  test('with the flag on the module registers the directory and the page', () {
    final module = PharmacyModule(directoryEntryEnabled: true);

    expect(module.id, 'pharmacy');
    expect(module.isNavModule, isFalse);
    expect(module.drawerEntries.map((entry) => entry.id).toList(), [
      'pharmacy',
    ]);

    final directory = module.standaloneRoutes.single as GoRoute;
    expect(directory.path, '/pharmacy');
    final detail = directory.routes!.single as GoRoute;
    expect(detail.path, ':id');
  });
}
