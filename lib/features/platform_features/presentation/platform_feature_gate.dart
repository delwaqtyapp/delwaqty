import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/platform_features/data/platform_features_repository.dart';

/// Shows [child] only while the platform feature [featureKey] is on. While the
/// switch is loading, unreadable or off it shows [otherwise] (nothing by
/// default), so a switched-off feature never flashes on screen.
///
/// Use it around any entry point or screen that belongs to a switchable
/// feature; adding a second switch needs no change here.
class PlatformFeatureGate extends ConsumerWidget {
  const PlatformFeatureGate({
    super.key,
    required this.featureKey,
    required this.child,
    this.otherwise = const SizedBox.shrink(),
  });

  final String featureKey;
  final Widget child;
  final Widget otherwise;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(platformFeatureEnabledProvider(featureKey));
    return on ? child : otherwise;
  }
}
