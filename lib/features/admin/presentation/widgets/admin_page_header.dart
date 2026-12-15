import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';

/// Consistent page title block for admin surfaces (title / subtitle / actions).
class AdminPageHeader extends StatelessWidget {
  const AdminPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    this.art,
  });

  final String title;
  final String? subtitle;
  final List<Widget>? actions;

  /// Opt-in: a genie laid over the header's empty end corner (wide screens
  /// only; the header layout does not change).
  final GenieKind? art;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Light keeps the exact brand ink it always rendered; dark
    // follows the theme so the title stays readable on the dark
    // scaffold instead of navy on near-black.
    final titleColor = theme.brightness == Brightness.dark
        ? theme.colorScheme.onSurface
        : const Color(0xFF1A1035);
    final subtitleColor = theme.brightness == Brightness.dark
        ? theme.colorScheme.onSurfaceVariant
        : const Color(0xFF6B7280);
    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Scale the title down instead of wrapping a long word
        // mid-character on narrow screens.
        SizedBox(
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              title,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: titleColor,
                height: 1.1,
              ),
            ),
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 6),
          Text(
            subtitle!,
            style: TextStyle(fontSize: 14, color: subtitleColor, height: 1.4),
          ),
        ],
      ],
    );
    final hasActions = actions != null && actions!.isNotEmpty;
    // Narrow screens: actions drop to their own wrapped row below the
    // title so they never squeeze it into a character column.
    final header = LayoutBuilder(
      builder: (context, constraints) {
        if (hasActions && constraints.maxWidth < 480) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleBlock,
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: actions!),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: titleBlock),
            if (hasActions) ...[const SizedBox(width: 16), ...actions!],
          ],
        );
      },
    );
    if (art == null || hasActions) return header;
    return GenieCorner(kind: art!, size: 64, child: header);
  }
}
