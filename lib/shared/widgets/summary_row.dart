import 'dart:math' as math;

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
///
/// Wrapping the label is only acceptable at its spaces. When a single word of
/// the label is wider than the column the amount leaves it, the row stacks
/// instead - the label above, the amount below - because a word broken
/// mid-way in Arabic reads as damage, not as a wrap. "الإجمالي" at 320dp
/// Arabic 2x is exactly that case: 91.1dp of word against a 91.1dp column.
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
    final TextStyle effectiveLabel =
        labelStyle ?? DefaultTextStyle.of(context).style;
    final TextStyle effectiveValue = valueStyle ?? effectiveLabel;
    final TextScaler scaler = MediaQuery.textScalerOf(context);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double valueWidth = _widest(
          value,
          effectiveValue,
          scaler,
          context,
        );
        final double labelColumn =
            constraints.maxWidth - AppSpacing.sm - valueWidth;
        final double labelWord = _widestWord(
          label,
          effectiveLabel,
          scaler,
          context,
        );

        if (labelColumn >= labelWord) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Flexible(child: Text(label, style: labelStyle)),
              const SizedBox(width: AppSpacing.sm),
              _value(effectiveValue),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(label, style: labelStyle),
            const SizedBox(height: 2),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: _value(effectiveValue),
            ),
          ],
        );
      },
    );
  }

  Widget _value(TextStyle? style) => isMoney
      ? ReadableFitText(value, style: style, atomic: true)
      : Text(value, style: style);

  static double _widest(
    String text,
    TextStyle style,
    TextScaler scaler,
    BuildContext context,
  ) {
    // Resolve against the ambient default: the page styles carry size and
    // weight, the family comes from the theme, and a painter that guesses the
    // family measures the wrong font (in tests, the fallback face is one em
    // per character and every word looks twice its real width).
    final TextStyle resolved = DefaultTextStyle.of(context).style.merge(style);
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: resolved),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout();
    return painter.width;
  }

  static double _widestWord(
    String text,
    TextStyle style,
    TextScaler scaler,
    BuildContext context,
  ) {
    double widest = 0;
    for (final String word in text.split(' ')) {
      if (word.isEmpty) continue;
      widest = math.max(widest, _widest(word, style, scaler, context));
    }
    return widest;
  }
}
