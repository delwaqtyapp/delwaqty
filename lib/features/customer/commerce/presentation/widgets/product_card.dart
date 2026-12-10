import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/product.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/favorite.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/favorite_button.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/utils/money_format.dart';

class ProductCard extends StatelessWidget {
  const ProductCard({required this.product, required this.onTap, super.key});

  final Product product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasDiscount =
        product.originalPrice != null && product.originalPrice! > product.price;
    // Above 1.3x text the two prices no longer fit on one line at a 139dp
    // grid cell, and the cell is already taller by then (the grid's
    // aspect ratio divides by the text scale), so the price moves to its
    // own line instead of being cut.
    final bool stackPrice = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final String priceText =
        '${formatMoney(product.price)} ${AppLocalizations.of(context).currencySymbol}';

    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      shadowColor: colorScheme.onSurface.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.25),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: AlignmentDirectional.topStart,
                        end: AlignmentDirectional.bottomEnd,
                        colors: [
                          colorScheme.primaryContainer.withValues(alpha: 0.45),
                          colorScheme.primaryContainer.withValues(alpha: 0.12),
                        ],
                      ),
                    ),
                    child: Icon(
                      Icons.shopping_bag_outlined,
                      size: 36,
                      color: colorScheme.primary,
                    ),
                  ),
                  if (hasDiscount)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.errorLight,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          // A discount badge is a number, not a word: it reads
                          // "-20%" left to right whatever the page direction is.
                          // In an RTL paragraph the sign resolves to the
                          // paragraph direction and lands after the number.
                          '-${((1 - product.price / product.originalPrice!) * 100).round()}%',
                          textDirection: TextDirection.ltr,
                          style: AppTextStyles.labelSmall.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  if (!product.isAvailable)
                    Container(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                      child: Center(
                        child: Text(
                          AppLocalizations.of(context).unavailable,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.surface,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    bottom: 4,
                    right: 4,
                    child: Container(
                      decoration: BoxDecoration(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.3,
                        ),
                        shape: BoxShape.circle,
                      ),
                      padding: const EdgeInsets.all(2),
                      child: FavoriteButton(
                        targetId: product.id,
                        type: FavoriteType.product,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      child: Text(
                        product.name,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(height: 4),
                    _PriceBlock(
                      paid: priceText,
                      original: hasDiscount
                          ? formatMoney(product.originalPrice!)
                          : null,
                      paidStyle: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.primary,
                      ),
                      // The size comes from the labelXSmall token rather than
                      // a raw number, and the rest from the theme so the card
                      // keeps its own font family.
                      originalStyle: theme.textTheme.bodySmall?.copyWith(
                        fontSize: AppTextStyles.labelXSmall.fontSize,
                        decoration: TextDecoration.lineThrough,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      canStack: stackPrice,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The price a customer pays always shows its currency, is never ellipsised
/// and is never scaled down. The struck-through original price is the
/// secondary number and yields in three steps: it shares the line when the
/// pair fits, it drops to its own line when the cell has the height for a
/// second line, and it is left out when neither is possible. The currency is
/// never the thing that goes.
///
/// The first two steps could be a `Wrap`, but the third cannot: below 1.3x
/// text the cell has no spare height, so a `Wrap` would push the struck price
/// onto a line the card does not have and overflow instead of leaving it out.
/// That is why the pair is measured here, and only when there is a struck
/// price to place.
class _PriceBlock extends StatelessWidget {
  const _PriceBlock({
    required this.paid,
    required this.original,
    required this.paidStyle,
    required this.originalStyle,
    required this.canStack,
  });

  final String paid;
  final String? original;
  final TextStyle? paidStyle;
  final TextStyle? originalStyle;
  final bool canStack;

  /// The struck price is shown only when the pair fits with this much to
  /// spare. A pair that lands inside a fraction of a pixel is not a fit: a
  /// device whose font resolves a hair wider would drop the comparison while
  /// the phone beside it kept it, so the same product would show two
  /// different cards. Four logical pixels is the gap between the two prices,
  /// which makes the threshold the same size as the thing it is measuring
  /// around, and it is comfortably more than the sub-pixel difference a font
  /// fallback produces.
  static const double _requiredSpare = 4;
  static const double _gap = 4;

  double _widthOf(BuildContext context, String text, TextStyle? style) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final double width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final String? struck = original;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double available = constraints.maxWidth;
        // No struck price means nothing to place: one text, no measurement.
        if (struck == null) {
          return Text(paid, style: paidStyle, maxLines: 1, softWrap: false);
        }
        final double paidWidth = _widthOf(context, paid, paidStyle);
        final double struckWidth = _widthOf(context, struck, originalStyle);
        if (paidWidth + _gap + struckWidth <= available - _requiredSpare) {
          return Row(
            children: <Widget>[
              // The paid price never shrinks: no Flexible, no ellipsis.
              Text(paid, style: paidStyle, maxLines: 1, softWrap: false),
              const SizedBox(width: _gap),
              Text(struck, style: originalStyle, maxLines: 1, softWrap: false),
            ],
          );
        }
        if (canStack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(paid, style: paidStyle, maxLines: 1, softWrap: false),
              Text(struck, style: originalStyle, maxLines: 1, softWrap: false),
            ],
          );
        }
        // No room beside the price and no height for a second line: the
        // struck price goes, the price and its currency stay, on one line.
        return Text(paid, style: paidStyle, maxLines: 1, softWrap: false);
      },
    );
  }
}
