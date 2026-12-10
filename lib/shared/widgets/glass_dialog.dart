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
                    child: _GlassDialogBody(
                      style:
                          theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ) ??
                          const TextStyle(),
                      child: content,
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
/// slim horizontal padding, so labels stay on one line and the row reads
/// balanced (primary and cancel aligned, same size).
class GlassDialogActions extends StatelessWidget {
  const GlassDialogActions({super.key, required this.actions});

  final List<Widget> actions;

  /// The patch scales with the text: a label at 2x is twice as tall, and a
  /// pill whose padding stayed at 1x leaves a descender sitting across its
  /// lower edge. Capped at 2x so a 3x system setting does not turn the row
  /// into a column of towers.
  static ButtonStyle _patchOf(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
    return ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(0, AppSpacing.d48 * scale)),
      // Zero at 1x, so the default-size dialog lays out exactly as it always
      // has: only the growth past 1x adds the room a taller label needs.
      padding: WidgetStatePropertyAll(
        EdgeInsetsDirectional.symmetric(
          horizontal: AppSpacing.d8,
          vertical: AppSpacing.d8 * (scale - 1.0),
        ),
      ),
    );
  }

  static ButtonStyle _merge(ButtonStyle? base, ButtonStyle patch) =>
      base == null ? patch : base.merge(patch);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final patch = _patchOf(context);
    return Theme(
      data: theme.copyWith(
        textButtonTheme: TextButtonThemeData(
          style: _merge(theme.textButtonTheme.style, patch),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: _merge(theme.filledButtonTheme.style, patch),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: _merge(theme.outlinedButtonTheme.style, patch),
        ),
      ),
      // Two labels stop sharing the width once the text is large: "Confirm"
      // beside "Back" at 2x on a 320dp dialog wraps inside its pill and the
      // pill collapses around it, on the one button that commits the action.
      // Past 1.3x the row becomes a column of full-width buttons instead -
      // nothing shrunk to fit, nothing wrapped inside a shape.
      child: MediaQuery.textScalerOf(context).scale(1.0) > 1.3
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < actions.length; i++) ...[
                  if (i > 0) const SizedBox(height: AppSpacing.d8),
                  actions[i],
                ],
              ],
            )
          : Row(
              children: [
                for (var i = 0; i < actions.length; i++) ...[
                  if (i > 0) const SizedBox(width: AppSpacing.d12),
                  Expanded(child: actions[i]),
                ],
              ],
            ),
    );
  }
}

/// The dialog body: a plain scroll view until the content is taller than the
/// space it has. Only then does it fade at the fold and reserve room under the
/// last line, so a body that fits keeps the layout it always had (the fade and
/// the padding change pixels, and a dialog that fits has nothing to fade).
class _GlassDialogBody extends StatefulWidget {
  const _GlassDialogBody({required this.style, required this.child});

  final TextStyle style;
  final Widget child;

  @override
  State<_GlassDialogBody> createState() => _GlassDialogBodyState();
}

class _GlassDialogBodyState extends State<_GlassDialogBody> {
  final _controller = ScrollController();
  bool _overflows = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Measured after layout, because whether the body overflows is only known
  /// once it has been laid out, and it changes when the content or the text
  /// scale does.
  void _scheduleOverflowCheck() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final overflows = _controller.position.maxScrollExtent > 0;
      if (overflows != _overflows) setState(() => _overflows = overflows);
    });
  }

  @override
  Widget build(BuildContext context) {
    _scheduleOverflowCheck();
    final body = SingleChildScrollView(
      controller: _controller,
      padding: _overflows
          ? const EdgeInsets.only(bottom: AppSpacing.d20)
          : EdgeInsets.zero,
      child: DefaultTextStyle(style: widget.style, child: widget.child),
    );
    if (!_overflows) return body;
    // A line cut by a hard edge reads as a rendering bug; a fade reads as
    // "there is more below".
    return ShaderMask(
      shaderCallback: (rect) {
        final fade = rect.height <= 0
            ? 0.0
            : (AppSpacing.d20 / rect.height).clamp(0.0, 0.5);
        return LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Colors.white, Colors.white, Colors.transparent],
          stops: [0.0, 1.0 - fade, 1.0],
        ).createShader(rect);
      },
      blendMode: BlendMode.dstIn,
      child: body,
    );
  }
}
