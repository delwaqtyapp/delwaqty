import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/core/module/shell_customization.dart';
import 'package:delwaqty/features/customer/orders/presentation/providers/active_orders_provider.dart';

/// The customer app's fill for the shared shell's slots.
///
/// The shell owns the Founder bar and never imports customer code, so the
/// bar's orders dot arrives through [founderNavOrdersDotProvider]. This is the
/// one place that joins the two: the dot is on exactly when the customer has an
/// order that is still moving.
///
/// [ActiveOrdersWatch] is mounted above the shell for the other half of the
/// join - it re-reads the source when one of the customer's orders changes, so
/// the dot clears when the order is delivered instead of waiting for a pull.
final List<Override> customerShellOverrides = <Override>[
  founderNavOrdersDotProvider.overrideWith(
    (ref) => ref.watch(hasActiveOrderProvider),
  ),
];
