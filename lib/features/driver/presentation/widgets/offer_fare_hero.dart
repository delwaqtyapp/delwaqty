import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/utils/currency_label.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// The fare, large, with its unit beside it and allowed to drop below it.
///
/// The amount and the unit are two children of a [Wrap], not one string. A Wrap
/// breaks between its children and never inside a word, so at 2x on a 320dp
/// screen the unit moves whole to the next line instead of splitting جنيه into
/// "ج" and "نيه", which reads as damage rather than as a longer label. At 1x it
/// stays beside the amount, because the wrap only happens when the line is
/// actually full.
///
/// The amount never wraps and never shrinks: the figure is what the captain is
/// deciding on, and a number that shrinks to fit its unit is a number he has to
/// lean in to read. The unit may move; the amount may not.
class OfferFareHero extends StatelessWidget {
  const OfferFareHero({
    super.key,
    required this.amount,
    required this.currency,
  });

  final num? amount;
  final String? currency;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 6,
      runSpacing: 2,
      children: <Widget>[
        Text(
          formatMoney(amount),
          maxLines: 1,
          softWrap: false,
          style: AppTextStyles.priceHero.copyWith(color: cs.onSurface),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(bottom: 6),
          child: Text(
            localizedCurrency(l10n, currency),
            maxLines: 1,
            softWrap: false,
            style: AppTextStyles.bodyLarge.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
