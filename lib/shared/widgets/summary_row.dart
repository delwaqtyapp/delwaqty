import 'dart:math' as math;

import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:flutter/material.dart';

/// A label and its value on one line, where the label is the one that gives
/// way.
///
/// The row this replaces put two unbounded [Text]s in a `spaceBetween` [Row],
/// so at 320dp with the 2x text scale the phone's accessibility setting
/// actually runs at, the pair was wider than the bar: the row overflowed by
/// 33px in Arabic, the leading letters of every label were cut off ("المجموع
/// الفرعي" read "موع الفرعي") and the striped overflow band was drawn over
/// them. A label that clips its own words is the app looking broken to the
/// person deciding whether to trust it.
///
/// So the label wraps at its spaces and keeps its words whole, and the value
/// stays on one line. The value only gives way when the label's longest word
/// cannot fit beside it, and then only down to [_minValueScale]: a price is
/// never allowed to wrap (a wrapped figure reads as a different figure), and
/// it is never squeezed past readable either.
///
/// Nothing moves sideways: the row keeps its two columns, the label at the
/// start and the amount at the end, exactly as the mockups draw it. On a wide
/// screen with normal text every row renders on one line, unchanged.
class SummaryRow extends StatelessWidget {
  const SummaryRow({
    super.key,
    required this.label,
    required this.value,
    this.labelStyle,
    this.valueStyle,
  });

  final String label;
  final String value;
  final TextStyle? labelStyle;
  final TextStyle? valueStyle;

  /// The narrowest the amount may be squeezed to leave the label its longest
  /// word on one line.
  static const double _minValueScale = 0.75;

  @override
  Widget build(BuildContext context) {
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final TextDirection direction = Directionality.of(context);
    final TextStyle base = DefaultTextStyle.of(context).style;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double valueWidth = _width(
          value,
          base.merge(valueStyle),
          scaler,
          direction,
        );
        final double labelWord = _widestWord(
          label,
          base.merge(labelStyle),
          scaler,
          direction,
        );
        const double gap = AppSpacing.sm;
        final double labelRoom = constraints.maxWidth - gap - valueWidth;
        final double valueCap = labelRoom >= labelWord
            ? valueWidth
            : math.max(
                math.min(valueWidth, constraints.maxWidth - gap - labelWord),
                valueWidth * _minValueScale,
              );

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Flexible(child: Text(label, style: labelStyle)),
            SizedBox(width: gap),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: valueCap),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  value,
                  maxLines: 1,
                  softWrap: false,
                  style: valueStyle,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// The width [text] needs on one line, measured with the same font the row
  /// renders with. The family comes from the ambient default: the page styles
  /// carry size and weight only, and a painter that guesses the family
  /// measures the wrong face.
  static double _width(
    String text,
    TextStyle style,
    TextScaler scaler,
    TextDirection direction,
  ) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: direction,
      textScaler: scaler,
    )..layout();
    return painter.width;
  }

  static double _widestWord(
    String text,
    TextStyle style,
    TextScaler scaler,
    TextDirection direction,
  ) {
    double widest = 0;
    for (final String word in text.split(' ')) {
      if (word.isEmpty) continue;
      widest = math.max(widest, _width(word, style, scaler, direction));
    }
    return widest;
  }
}
