import 'package:flutter/material.dart';

class NavPillButton extends StatelessWidget {
  const NavPillButton({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
    required this.colorScheme,
    this.icon,
    this.labelVisible = true,
  });

  final IconData? icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final ColorScheme colorScheme;

  final bool labelVisible;

  @override
  Widget build(BuildContext context) {
    final showLabel = isSelected || labelVisible;
    // Dark mode needs a lighter foreground: colorScheme.primary on the 12%
    // primary fill measures 3.56:1 on the dark surface (under the 4.5:1 AA
    // bar for 13sp text), while onPrimaryContainer measures 11.67:1. Light
    // mode keeps primary, which measures 5.18:1 on the same fill.
    final selectedForeground = Theme.of(context).brightness == Brightness.dark
        ? colorScheme.onPrimaryContainer
        : colorScheme.primary;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(
          horizontal: isSelected ? 16 : 12,
          vertical: 8,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: isSelected
              ? colorScheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 24,
                color: isSelected
                    ? selectedForeground
                    : colorScheme.onSurfaceVariant,
              ),
              if (showLabel) const SizedBox(width: 8),
            ],
            if (showLabel)
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isSelected
                        ? selectedForeground
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
