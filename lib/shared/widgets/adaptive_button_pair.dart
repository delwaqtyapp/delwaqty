import 'package:flutter/material.dart';

/// Two buttons that sit side by side while both labels fit and stack instead
/// of shrinking the words when they do not.
///
/// A Row of two buttons does not fail loudly when the text scale grows: each
/// label ellipsises to "واتسا..." or "اتصال..." at 2x, with no exception, no
/// overflow stripe, the same picture in a release build and no test failing.
/// This pair asks OverflowBar to lay the two children out in a row only when
/// they fit, so the labels stay whole and the pair grows downwards instead.
class AdaptiveButtonPair extends StatelessWidget {
  const AdaptiveButtonPair({
    super.key,
    required this.first,
    required this.second,
    this.spacing = 10,
    this.stackSpacing = 8,
  });

  final Widget first;
  final Widget second;
  final double spacing;
  final double stackSpacing;

  @override
  Widget build(BuildContext context) {
    return OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      overflowAlignment: OverflowBarAlignment.center,
      spacing: spacing,
      overflowSpacing: stackSpacing,
      children: [first, second],
    );
  }
}
