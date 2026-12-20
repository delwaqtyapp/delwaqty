import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/module/shell_customization.dart';
import 'package:delwaqty/customer/shell_wiring.dart';
import 'package:delwaqty/features/customer/orders/presentation/providers/active_orders_provider.dart';

/// The bar's dot and the orders source are two halves that have to be joined
/// in one place. The shell cannot import customer code and the orders source
/// cannot reach into the shell, so the join lives in [customerShellOverrides] -
/// and this pins that it follows the orders source rather than anything else.
void main() {
  test('the shell dot follows the live orders source', () {
    final container = ProviderContainer(
      overrides: [
        ...customerShellOverrides,
        hasActiveOrderProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(founderNavOrdersDotProvider), isTrue);
  });

  test('no moving order means no dot', () {
    final container = ProviderContainer(
      overrides: [
        ...customerShellOverrides,
        hasActiveOrderProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(founderNavOrdersDotProvider), isFalse);
  });

  test('the slot is off for any app that does not fill it', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(founderNavOrdersDotProvider), isFalse);
  });
}
