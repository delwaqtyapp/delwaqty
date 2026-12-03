import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';

/// One product image block for the commerce surfaces: the network image when
/// the product has one, a soft gradient placeholder while it loads, and the
/// tidy bag fallback only when the product truly has no image or the fetch
/// fails. Never a blank box.
class ProductImage extends StatelessWidget {
  const ProductImage({
    super.key,
    this.url,
    this.borderRadius,
    this.iconSize = 28,
  });

  final String? url;
  final BorderRadius? borderRadius;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = borderRadius ?? AppSpacing.borderRadiusCard;
    Widget fallback({bool loading = false}) => Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [cs.primaryContainer.withValues(alpha: 0.3), cs.surface],
        ),
        borderRadius: radius,
      ),
      child: loading
          ? const SizedBox.expand()
          : Center(
              child: Icon(
                Icons.shopping_bag_outlined,
                size: iconSize,
                color: cs.primary.withValues(alpha: 0.4),
              ),
            ),
    );
    final u = url;
    if (u == null || u.trim().isEmpty) return fallback();
    return ClipRRect(
      borderRadius: radius,
      child: Image.network(
        u,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        loadingBuilder: (context, child, progress) =>
            progress == null ? child : fallback(loading: true),
        errorBuilder: (_, _, _) => fallback(),
      ),
    );
  }
}
