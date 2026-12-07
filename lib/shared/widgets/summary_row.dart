import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/shared/widgets/readable_fit_text.dart';
import 'package:flutter/material.dart';

/// A label and its value on one line, where the label gives way.
///
/// The label is the row's only flexible child, so it takes whatever the value
/// does not need and wraps when the row is too narrow for both. Before this,
/// the cart and the checkout summary both let the value keep its intrinsic
/// width and the label be squeezed: at 320dp Arabic with 2x text the cart
/// clipped the first letters of every label off the right edge, and the
/// checkout ellipsised them ("المجموع الفرعي" read "المجموع...").
///
/// A money value is atomic: one line, never broken, never clipped, shrunk only
/// when it alone is wider than the row. A non-money value (a delivery time, a
/// phone number) simply wraps.
class SummaryRow extends StatelessWidget {
  const SummaryRow({
    super.key,
    required this.label,
    required this.value,
    this.labelStyle,
    this.valueStyle,
    this.isMoney = true,
  });

  final String label;
  final String value;
  final TextStyle? labelStyle;
  final TextStyle? valueStyle;
  final bool isMoney;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Flexible(child: Text(label, style: labelStyle)),
        const SizedBox(width: AppSpacing.sm),
        if (isMoney)
          ReadableFitText(value, style: valueStyle, atomic: true)
        else
          Text(value, style: valueStyle),
      ],
    );
  }
}
