import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The screen for a location this app has no route for.
///
/// A stale push, an old deep link, or a notification written for another app
/// context can all point at a route the running app no longer registers. The
/// previous errorBuilder printed the raw path as bare text and offered no way
/// out, which reads as a broken app rather than a wrong link. This page says
/// what happened, keeps the path small for support, and puts the person back on
/// the home screen in one tap.
class RouteNotFoundPage extends StatelessWidget {
  const RouteNotFoundPage({super.key, this.location, this.onBackToHome});

  /// The location that failed to match. Shown small, for support.
  final String? location;

  /// Overrides the default `context.go('/home')` so the page can be tested
  /// without a router.
  final VoidCallback? onBackToHome;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final shown = location ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(l10n.pageNotFound)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.explore_off_rounded,
                size: 56,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                l10n.pageNotFound,
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              if (shown.isNotEmpty) ...[
                const SizedBox(height: 8),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    shown,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: onBackToHome ?? () => context.go('/home'),
                icon: const Icon(Icons.home_rounded),
                label: Text(l10n.backToHome),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
