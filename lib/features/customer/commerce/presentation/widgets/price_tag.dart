import 'package:flutter/material.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/money_text.dart';

class PriceTag extends StatelessWidget {
  const PriceTag({
    required this.price,
    this.originalPrice,
    this.size = 'medium',
    super.key,
  });

  final double price;
  final double? originalPrice;
  final String size;

  TextStyle _priceStyle(BuildContext context) {
    final base = size == 'small'
        ? Theme.of(context).textTheme.bodySmall
        : size == 'large'
        ? Theme.of(context).textTheme.titleLarge
        : Theme.of(context).textTheme.titleMedium;
    return (base ?? const TextStyle()).copyWith(
      fontWeight: FontWeight.bold,
      color: Theme.of(context).colorScheme.primary,
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasDiscount = originalPrice != null && originalPrice! > price;
    final l10n = AppLocalizations.of(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MoneyText(
          amount: price,
          currencySymbol: l10n.currencySymbol,
          style: _priceStyle(context),
        ),
        if (hasDiscount) ...[
          const SizedBox(width: 6),
          MoneyText(
            amount: originalPrice,
            style: TextStyle(
              fontSize: size == 'small' ? 10 : 12,
              decoration: TextDecoration.lineThrough,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}
