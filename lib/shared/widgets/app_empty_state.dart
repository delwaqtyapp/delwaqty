import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';

/// Canonical empty-state widget for the whole platform.
///
/// Merges the old `EmptyState` / `PremiumEmptyState` pair: the premium
/// visual (gradient illustration disc, gentle bounce, token spacing) is now
/// the single look. The legacy names remain as deprecated aliases.
class AppEmptyState extends StatefulWidget {
  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.illustrationColor,
    this.art,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color? illustrationColor;

  /// Opt-in: a 120dp delivery-genie illustration. Null uses the 64dp icon disc.
  final GenieKind? art;

  @override
  State<AppEmptyState> createState() => _AppEmptyStateState();
}

class _AppEmptyStateState extends State<AppEmptyState>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bounceController;
  late final Animation<double> _bounceAnimation;

  @override
  void initState() {
    super.initState();
    _bounceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _bounceAnimation = Tween<double>(begin: 0, end: -12).animate(
      CurvedAnimation(parent: _bounceController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _bounceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Two roles, two tokens: the disc is a fill/tint and keeps primary;
    // the icon is a glyph and takes primaryForeground. In dark the old
    // single primary icon measured 2.68-2.90:1 on the disc (< 3.0).
    final discColor = widget.illustrationColor ?? colorScheme.primary;
    final iconColor = widget.illustrationColor ?? colorScheme.primaryForeground;

    // Content-sized and scrollable: at narrow widths and large text
    // scales the message wraps and the action button must never be
    // pushed off-screen or covered.
    return LayoutBuilder(
      builder: (context, constraints) {
        final artSize = widget.art == null ? AppSpacing.d64 : 120.0;
        final iconSize = widget.art == null ? AppSpacing.d32 : 56.0;
        final content = Padding(
          padding: const EdgeInsets.all(AppSpacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: _bounceAnimation,
                builder: (context, child) {
                  return Transform.translate(
                    offset: Offset(0, _bounceAnimation.value),
                    child: child,
                  );
                },
                child: widget.art == null
                    ? Container(
                        width: artSize,
                        height: artSize,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: AlignmentDirectional.topStart,
                            end: AlignmentDirectional.bottomEnd,
                            colors: [
                              discColor.withValues(alpha: 0.15),
                              discColor.withValues(alpha: 0.05),
                            ],
                          ),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: discColor.withValues(alpha: 0.2),
                            width: 2,
                          ),
                        ),
                        child: Icon(
                          widget.icon,
                          size: iconSize,
                          color: iconColor,
                        ),
                      )
                    : GenieArt(kind: widget.art!, size: artSize),
              ),
              const SizedBox(height: AppSpacing.xl),
              Text(
                widget.title,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                widget.message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
              if (widget.actionLabel != null && widget.onAction != null) ...[
                const SizedBox(height: AppSpacing.xl),
                FilledButton.tonal(
                  onPressed: widget.onAction,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xxl,
                      vertical: AppSpacing.md,
                    ),
                    shape: const RoundedRectangleBorder(
                      borderRadius: AppSpacing.borderRadiusLg,
                    ),
                  ),
                  child: Text(widget.actionLabel!),
                ),
              ],
            ],
          ),
        );
        final scrollable = SingleChildScrollView(
          child: constraints.hasBoundedHeight
              ? ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(child: content),
                )
              : content,
        );
        return scrollable;
      },
    );
  }
}
