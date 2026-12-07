import 'package:flutter/material.dart';

import 'package:delwaqty/core/theme/app_text_styles.dart';

/// The style an app bar title takes at this width.
///
/// A title steps down one size below 360dp instead of shrinking to fit: a fit
/// makes the type size a function of how long the string happens to be, so two
/// app bars show the same role at different sizes, and the numbers are not a
/// solution - "سلة المشتريات" fit-scaled into the space the cart bar leaves is
/// 53% of 22px, about 11.7px. A step is one rule, stated once, that every
/// screen shares.
///
/// The family is the theme's, not this file's: [AppTextStyles] carries none on
/// purpose, and appBarTheme supplies it.
TextStyle appBarTitleStyle(BuildContext context) {
  final bool narrow = MediaQuery.sizeOf(context).width < 360;
  return narrow ? AppTextStyles.titleMedium : AppTextStyles.titleLarge;
}

/// A screen title that obeys [appBarTitleStyle].
///
/// 320dp is not the edge case in this market, it is the common cheap-Android
/// width, so the smaller title is the one most people see.
class AppBarTitle extends StatelessWidget {
  const AppBarTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: appBarTitleStyle(context), maxLines: 1);
  }
}
