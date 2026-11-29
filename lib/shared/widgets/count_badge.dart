import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';

/// Red count pill. Renders nothing at zero or below, shows "99+" past 99.
/// [semanticsLabel] is what a screen reader says instead of the bare number.
class CountBadge extends StatelessWidget {
  const CountBadge({super.key, required this.count, this.semanticsLabel});

  final int count;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.error,
        borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: TextStyle(
          fontSize: 11,
          color: scheme.onError,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    if (semanticsLabel == null) return pill;
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: pill,
    );
  }
}
