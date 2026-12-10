import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';

/// The light dim behind every glass dialog: the page behind must stay
/// clearly visible, so the barrier only dims slightly.
final kGlassBarrierColor = Colors.black.withValues(alpha: 0.15);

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
      barrierColor: kGlassBarrierColor,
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
                ? Colors.black.withValues(alpha: 0.38)
                : Colors.white.withValues(alpha: 0.55),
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
                  GlassDialogActions(actions: actions),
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
        horizontal: AppSpacing.d24,
        vertical: AppSpacing.d24,
      ),
      child: Stack(
        alignment: AlignmentDirectional.topCenter,
        clipBehavior: Clip.none,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.only(
              top: genieAsset == null ? 0 : _genieHeight - AppSpacing.d16,
            ),
            child: card,
          ),
          if (genieAsset != null)
            Image.asset(genieAsset!, height: _genieHeight),
          PositionedDirectional(
            top:
                (genieAsset == null ? 0 : _genieHeight - AppSpacing.d16) +
                AppSpacing.d8,
            start: AppSpacing.d8,
            child: IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              style: IconButton.styleFrom(
                backgroundColor: isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.06),
              ),
              icon: const Icon(Icons.close_rounded, size: 20),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }
}

/// The button row of every glass dialog: all actions get the same height and
/// slim horizontal padding, and they share the row evenly while their labels
/// fit. An action whose label cannot fit at the current text scale takes its
/// own line instead of breaking a word, so the row reads balanced at 1x and
/// stays readable at 2x.
class GlassDialogActions extends StatelessWidget {
  const GlassDialogActions({super.key, required this.actions});

  final List<Widget> actions;

  static const _patch = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, AppSpacing.d48)),
    padding: WidgetStatePropertyAll(
      EdgeInsetsDirectional.symmetric(horizontal: AppSpacing.d8),
    ),
  );

  static ButtonStyle _merge(ButtonStyle? base) =>
      base == null ? _patch : base.merge(_patch);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textButtonTheme: TextButtonThemeData(
          style: _merge(theme.textButtonTheme.style),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: _merge(theme.filledButtonTheme.style),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: _merge(theme.outlinedButtonTheme.style),
        ),
      ),
      // Equal shares while the labels fit; one action per line when they do
      // not. The Row this replaces split the card evenly no matter how wide a
      // label was, so at 320dp and text scale 2 "Confirm" broke inside the
      // word ("Confi" / "rm") and "تأكيد" broke into "تأكي" / "د". The
      // AlertDialog this widget replaced stacked its actions and never did
      // that, so this restores behaviour we already had rather than choosing
      // a new one.
      //
      // The squeeze was in this widget before it reached the checkout total
      // dialog (#1054); that PR is only where it first landed on a customer
      // money screen. This is a fix to the shared row, not to that dialog.
      //
      // A half-width floor keeps the current look exactly while the labels
      // fit, and lets an action that cannot fit grow to its own width and
      // take its own line instead of breaking a word. Shrinking the label to
      // fit is the other option and it is the wrong one: at 2x text scale the
      // point is that the words stay the size the reader asked for.
      child: LayoutBuilder(
        builder: (context, constraints) {
          final share =
              (constraints.maxWidth - AppSpacing.d12 * (actions.length - 1)) /
              actions.length;
          return Wrap(
            alignment: WrapAlignment.end,
            spacing: AppSpacing.d12,
            runSpacing: AppSpacing.d8,
            children: [
              for (final action in actions)
                ConstrainedBox(
                  constraints: BoxConstraints(minWidth: share),
                  child: action,
                ),
            ],
          );
        },
      ),
    );
  }
}
