import 'package:flutter/material.dart';

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.wrapIfNeeded = false,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Keep a title and action readable when their combined scaled text no
  /// longer fits on one line.
  final bool wrapIfNeeded;

  @override
  Widget build(BuildContext context) {
    final titleText = Text(
      title,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w600),
      overflow: wrapIfNeeded ? null : TextOverflow.ellipsis,
    );
    final action = actionLabel != null && onAction != null
        ? TextButton(onPressed: onAction, child: Text(actionLabel!))
        : null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: wrapIfNeeded
          ? Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [titleText, if (action != null) action],
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: titleText),
                if (action != null) action,
              ],
            ),
    );
  }
}
