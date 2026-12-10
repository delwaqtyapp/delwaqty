import 'package:delwaqty/core/utils/money_format.dart';
import 'package:flutter/material.dart';

/// The only widget that turns a money amount into text.
///
/// Two things go wrong when a screen formats its own money, and both have:
/// a hand-rolled `toStringAsFixed` prints `33` where the customer is charged
/// `33.40`, and a figure built somewhere else rounds by a different rule from
/// the figure the same screen shows two rows up, so the parts stop adding up
/// to the total beside them. So there is one entry point: an amount goes into
/// [MoneyText], and [MoneyText] is the only place in the app that calls
/// [formatMoney].
///
/// [label], [prefix], [suffix] and [currencySymbol] exist so that a figure
/// sitting inside a sentence ("coupon applied -10 EGP", "add to cart - 40
/// EGP") is still a [MoneyText] rather than a string a screen assembles
/// itself. If a surface needs a shape this widget cannot draw, add it here
/// rather than formatting the number at the call site.
///
/// The style is the caller's: this widget draws the figure, it does not
/// choose the type. A price in a summary row and a price in a hero card are
/// the same number in different type.
class MoneyText extends StatelessWidget {
  const MoneyText({
    super.key,
    required this.amount,
    this.style,
    this.label,
    this.prefix = '',
    this.currencySymbol,
    this.suffix,
    this.currency = 'EGP',
    this.whenNull = '',
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
  });

  /// The amount in the currency's major unit (pounds for EGP), as the server
  /// stores it. A null or non-finite amount renders [whenNull]: "Infinity" is
  /// not money and a zero nobody measured is worse than nothing.
  final num? amount;

  final TextStyle? style;

  /// Text before the figure, e.g. "coupon applied".
  final String? label;

  /// Text between the label and the figure, e.g. `-` for a discount.
  final String prefix;

  /// Text after the figure, e.g. `ج.م`. A null symbol prints the figure alone.
  final String? currencySymbol;

  /// Text after the symbol, e.g. `للوحدة` ("each").
  final String? suffix;

  final String currency;

  /// What a null amount renders as. Empty by default.
  final String whenNull;

  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;

  /// The string this widget draws. Public only so a test can assert on it;
  /// a screen that needs the text should render the widget.
  String get text {
    final String figure = formatMoney(
      amount,
      currency: currency,
      whenNull: whenNull,
    );
    if (figure.isEmpty) return whenNull;
    final buffer = StringBuffer();
    if (label != null && label!.isNotEmpty) {
      buffer
        ..write(label)
        ..write(' ');
    }
    buffer.write(prefix);
    buffer.write(figure);
    if (currencySymbol != null && currencySymbol!.isNotEmpty) {
      buffer
        ..write(' ')
        ..write(currencySymbol);
    }
    if (suffix != null && suffix!.isNotEmpty) {
      buffer
        ..write(' ')
        ..write(suffix);
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
    );
  }
}
