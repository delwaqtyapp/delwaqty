import 'package:flutter/material.dart';

/// Standard admin surface card — theme surface, soft brand shadow,
/// rounded 16. The surface comes from the theme (white in light,
/// the dark surface in dark) so card text, which follows the
/// theme's onSurface, stays readable in both modes.
class AdminCard extends StatelessWidget {
  const AdminCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x0F6241C8)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A6241C8),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Padding(padding: padding, child: child),
    );
    if (onTap == null) return surface;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: surface,
      ),
    );
  }
}
