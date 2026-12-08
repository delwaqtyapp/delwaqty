import 'package:flutter/material.dart';
import 'package:delwaqty/data/datasources/remote/supabase_product_images_data_source.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Merchant gallery editor: thumbnails with remove buttons, long-press drag to
/// reorder (first image is the main one) and an "add photos" tile.
class ProductImagesEditor extends StatelessWidget {
  const ProductImagesEditor({
    super.key,
    required this.urls,
    this.onReorder,
    this.onRemove,
    this.onAdd,
    this.isUploading = false,
    this.max = maxProductImages,
  });

  final List<String> urls;

  /// Null disables the action. The form passes null while the saved gallery
  /// could not be read, so a half-known list cannot be edited into a write.
  final void Function(int from, int to)? onReorder;
  final void Function(int index)? onRemove;
  final VoidCallback? onAdd;
  final bool isUploading;
  final int max;

  static const double _gap = 10;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final canAdd = onAdd != null && urls.length < max;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppSpacing.d20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.productImagesTitle,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: AppTextStyles.titleSmall.fontSize,
                    ),
                  ),
                ),
                Text(
                  l10n.productImagesCount('${urls.length}', '$max'),
                  key: const ValueKey('product-images-count'),
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: AppTextStyles.bodySmall.fontSize,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              l10n.productImagesHint,
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: AppTextStyles.bodySmall.fontSize,
              ),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, c) {
                final size = (c.maxWidth - _gap * 2) / 3;
                return Wrap(
                  spacing: _gap,
                  runSpacing: _gap,
                  children: [
                    for (var i = 0; i < urls.length; i++)
                      if (onReorder == null)
                        SizedBox(
                          width: size,
                          height: size,
                          child: _tile(context, l10n, scheme, i, size),
                        )
                      else
                        _DraggableTile(
                          index: i,
                          size: size,
                          onReorder: onReorder!,
                          child: _tile(context, l10n, scheme, i, size),
                        ),
                    if (canAdd) _addTile(context, l10n, scheme, size),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            Text(
              l10n.productImagesFormats,
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: AppTextStyles.bodySmall.fontSize,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme scheme,
    int i,
    double size,
  ) {
    final isMain = i == 0;
    return Container(
      key: ValueKey('product-image-tile-$i'),
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppSpacing.d16),
        border: Border.all(
          color: isMain ? scheme.primary : Colors.white,
          width: isMain ? 3 : 2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.network(
            urls[i],
            fit: BoxFit.cover,
            cacheWidth: 300,
            errorBuilder: (_, _, _) => ColoredBox(
              color: scheme.surfaceContainerHighest,
              child: Icon(
                Icons.broken_image_outlined,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          if (onRemove != null)
            PositionedDirectional(
              top: 4,
              start: 4,
              child: Semantics(
                button: true,
                label: l10n.productImagesRemove,
                child: GestureDetector(
                  key: ValueKey('product-image-remove-$i'),
                  onTap: () => onRemove!(i),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.close,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          if (isMain)
            PositionedDirectional(
              top: 5,
              end: 5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(AppSpacing.d8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 1,
                  ),
                  child: Text(
                    l10n.productImagesMainBadge,
                    style: TextStyle(
                      color: scheme.onPrimary,
                      fontSize: AppTextStyles.labelSmall.fontSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          PositionedDirectional(
            bottom: 5,
            end: 5,
            child: CircleAvatar(
              radius: 11,
              backgroundColor: Colors.white,
              child: Text(
                '${i + 1}',
                style: TextStyle(
                  color: scheme.primary,
                  fontSize: AppTextStyles.bodySmall.fontSize,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _addTile(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme scheme,
    double size,
  ) {
    final labelStyle = TextStyle(
      color: scheme.primary,
      fontSize: AppTextStyles.bodySmall.fontSize,
      fontWeight: FontWeight.w700,
    );
    // The tile takes the label's measured width, not the other way round. A
    // fixed square cell is sized against 1x metrics: at a 2x text scale the
    // Arabic label is wider than the cell and the old square pushed it out
    // past its own border, so the tile a merchant sees first was a clipped
    // one. Measured with the user's own scaler and the ambient text style,
    // so the width is right at every scale and the label never wraps.
    final labelPainter = TextPainter(
      text: TextSpan(
        text: l10n.productImagesAdd,
        style: DefaultTextStyle.of(context).style.merge(labelStyle),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    const labelPad = 8.0;
    final neededWidth = labelPainter.width.ceilToDouble() + labelPad * 2;
    final neededHeight = 28 + 2 + labelPainter.height + 12;
    final width = neededWidth > size ? neededWidth : size;
    final height = neededHeight > size ? neededHeight : size;
    return InkWell(
      key: const ValueKey('product-images-add'),
      borderRadius: BorderRadius.circular(AppSpacing.d16),
      onTap: isUploading ? null : onAdd,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(AppSpacing.d16),
          border: Border.all(color: scheme.primary, width: 1.5),
        ),
        child: isUploading
            ? const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add, size: 28, color: scheme.primary),
                  const SizedBox(height: 2),
                  Text(
                    l10n.productImagesAdd,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    softWrap: false,
                    style: labelStyle,
                  ),
                ],
              ),
      ),
    );
  }
}

class _DraggableTile extends StatelessWidget {
  const _DraggableTile({
    required this.index,
    required this.size,
    required this.onReorder,
    required this.child,
  });

  final int index;
  final double size;
  final void Function(int from, int to) onReorder;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DragTarget<int>(
      onWillAcceptWithDetails: (d) => d.data != index,
      onAcceptWithDetails: (d) => onReorder(d.data, index),
      builder: (context, candidate, _) {
        final hovering = candidate.isNotEmpty;
        return LongPressDraggable<int>(
          data: index,
          feedback: Material(
            color: Colors.transparent,
            elevation: 8,
            child: Transform.rotate(
              angle: -0.07,
              child: SizedBox(width: size, height: size, child: child),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.3, child: child),
          child: AnimatedScale(
            scale: hovering ? 0.94 : 1,
            duration: const Duration(milliseconds: 120),
            child: child,
          ),
        );
      },
    );
  }
}
