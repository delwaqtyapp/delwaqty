import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';

/// Platform glass dialog: a translucent, blurred card floating over the
/// page, matching the share modal and the app-shell exit dialog. Drop-in
/// replacement for a plain AlertDialog - pass the same title/content/actions
/// and the fields stay untouched. [genieAsset] perches a genie illustration
/// on the card's top edge; use it only on light, non-destructive dialogs.
class GlassDialog extends StatelessWidget {
  const GlassDialog({
    super.key,
    this.title,
    required this.content,
    required this.actions,
    this.genieAsset,
  });

  final Widget? title;
  final Widget content;
  final List<Widget> actions;
  final String? genieAsset;

  static const double _genieHeight = 72;

  /// Shows the dialog with the platform's glass barrier. Callers already
  /// holding a showDialog can instead swap AlertDialog for GlassDialog and
  /// set barrierColor to Colors.black.withValues(alpha: 0.28).
  static Future<T?> show<T>(
    BuildContext context, {
    Widget? title,
    required Widget content,
    required List<Widget> actions,
    String? genieAsset,
  }) {
    return showDialog<T>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.28),
      builder: (_) => GlassDialog(
        title: title,
        content: content,
        actions: actions,
        genieAsset: genieAsset,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppSpacing.radiusSheet),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.black.withValues(alpha: 0.06),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.14),
            blurRadius: 32,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppSpacing.radiusSheet),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          // The glass tint is painted by the Material itself so ListTiles
          // and TextFields inside the dialog keep their ink splashes and
          // selection handles.
          child: Material(
            color: isDark
                ? Colors.black.withValues(alpha: 0.55)
                : Colors.white.withValues(alpha: 0.78),
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                AppSpacing.d20,
                genieAsset == null ? AppSpacing.d20 : AppSpacing.d24,
                AppSpacing.d20,
                AppSpacing.d16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (genieAsset != null)
                    const SizedBox(height: AppSpacing.d12),
                  if (title != null) ...[
                    DefaultTextStyle(
                      style:
                          theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ) ??
                          const TextStyle(),
                      textAlign: TextAlign.center,
                      child: title!,
                    ),
                    const SizedBox(height: AppSpacing.d12),
                  ],
                  Flexible(
                    child: SingleChildScrollView(
                      child: DefaultTextStyle(
                        style:
                            theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ) ??
                            const TextStyle(),
                        child: content,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.d16),
                  Row(
                    children: [
                      for (var i = 0; i < actions.length; i++) ...[
                        if (i > 0) const SizedBox(width: AppSpacing.d12),
                        Expanded(child: actions[i]),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.d32,
        vertical: AppSpacing.d24,
      ),
      child: genieAsset == null
          ? card
          : Stack(
              alignment: AlignmentDirectional.topCenter,
              clipBehavior: Clip.none,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    top: _genieHeight - AppSpacing.d16,
                  ),
                  child: card,
                ),
                Image.asset(genieAsset!, height: _genieHeight),
              ],
            ),
    );
  }
}
