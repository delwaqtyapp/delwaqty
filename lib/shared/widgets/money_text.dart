import 'package:flutter/material.dart';

/// A money figure and its currency, drawn as one unbreakable run.
///
/// Arabic sets a currency as "ج.م" - a letter, a full stop, a letter - and the
/// line breaker treats that full stop as a legal break, so at a narrow width or
/// a large text scale an amount renders as "1830.75 ج." on one line and "م" on
/// the next, or as "1234.5" / "0" / "ج.م" across three. A customer reading a
/// balance then reads a number that is not the number.
///
/// So: no wrapping, and if the figure does not fit, the whole run scales down
/// together rather than being split. Scaling keeps every digit visible;
/// ellipsis would hide them, which is worse for money than a smaller type.
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.text, {
    super.key,
    this.style,
    this.alignment = AlignmentDirectional.centerStart,
    this.textAlign,
  });

  /// The formatted amount, currency included - usually
  /// `l10n.amountWithCurrency(formatMoney(x), l10n.currencySymbol)`.
  final String text;
  final TextStyle? style;
  final AlignmentGeometry alignment;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        textAlign: textAlign,
        style: style,
      ),
    );
  }
}
