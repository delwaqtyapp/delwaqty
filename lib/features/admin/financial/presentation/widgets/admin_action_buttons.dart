import 'package:flutter/material.dart';

/// Action row for admin money-review cards (605 UI review).
///
/// Buttons sit side by side at normal text scale and stack full width when
/// the text scaler reaches 1.3, so Arabic labels never wrap mid-word at
/// large accessibility text sizes. Labels are single-line, no soft wrap;
/// [adminActionLabel] scales the text down instead of letting it wrap.
class AdminActionButtons extends StatelessWidget {
  const AdminActionButtons({super.key, required this.buttons});

  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) {
    final factor = MediaQuery.textScalerOf(context).scale(1);
    if (buttons.length == 1) {
      return SizedBox(width: double.infinity, child: buttons.single);
    }
    if (factor >= 1.3) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < buttons.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            buttons[i],
          ],
        ],
      );
    }
    return Row(
      children: [
        for (var i = 0; i < buttons.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: buttons[i]),
        ],
      ],
    );
  }
}

/// One-line button label that shrinks instead of wrapping mid-word.
Widget adminActionLabel(String text) => FittedBox(
  fit: BoxFit.scaleDown,
  child: Text(text, maxLines: 1, softWrap: false),
);
