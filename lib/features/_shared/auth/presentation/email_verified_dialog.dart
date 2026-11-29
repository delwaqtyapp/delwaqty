import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/core/router/post_auth_route.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_approval_popup.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/recovery_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/auth_link_guard.dart';

void showEmailVerifiedDialog(BuildContext context) {
  final l10n = AppLocalizations.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      icon: const Icon(
        Icons.mark_email_read_rounded,
        color: AppColors.brandPurple,
        size: 56,
      ),
      title: Center(child: Text(l10n.emailVerifiedTitle)),
      content: Text(l10n.emailVerifiedBody, textAlign: TextAlign.center),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.emailVerifiedOk),
        ),
      ],
    ),
  );
}

Future<void> handleEmailConfirmedDeepLink(
  WidgetRef ref, {
  required GlobalKey<NavigatorState> navigatorKey,
}) async {
  // A PKCE recovery link (?code=...) looks like any login callback; the SDK
  // only raises its recovery event after the code exchange finishes. Give it
  // a moment, and never show "email verified" over the set-new-password page.
  for (var i = 0; i < 8 && !RecoveryGate.pending.value; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  if (RecoveryGate.pending.value) return;
  await ref.read(authStateProvider.notifier).checkAuthStatus();
  if (RecoveryGate.pending.value) return;
  final state = ref.read(authStateProvider);
  final context = navigatorKey.currentContext;
  if (state is AuthAuthenticated && context != null && context.mounted) {
    showEmailVerifiedDialog(context);
  }
}

bool _activationRunning = false;
final Set<String> _activationHandled = <String>{};

@visibleForTesting
void resetActivationForTest() {
  _activationRunning = false;
  _activationHandled.clear();
}

String activationCelebrationKey(String userId) =>
    'activation_celebration_shown_$userId';

/// The activation email was tapped (the resolver only routes here for a link
/// that carries a PKCE `code`). AuthLinkGuard exchanges that code; the
/// session is kept and celebrated ONLY when that exchange succeeded for the
/// signed-in member (so a session that was already there, or one planted by
/// another link, never counts). Without a successful exchange (link opened on
/// another device, expired) it behaves as before: sign out, login page, plain
/// "account is active" dialog.
Future<void> handleEmailActivatedDeepLink(
  WidgetRef ref, {
  required GlobalKey<NavigatorState> navigatorKey,
  required GoRouter router,
  Duration wait = const Duration(seconds: 7),
}) async {
  // The stream and the cold-start check can both deliver the same link.
  if (_activationRunning) return;
  _activationRunning = true;
  try {
    await _activate(
      ref,
      navigatorKey: navigatorKey,
      router: router,
      wait: wait,
    );
  } finally {
    _activationRunning = false;
  }
}

Future<void> _activate(
  WidgetRef ref, {
  required GlobalKey<NavigatorState> navigatorKey,
  required GoRouter router,
  required Duration wait,
}) async {
  // A small spinner only while the exchange is still pending.
  DialogRoute<void>? spinner;
  if (!AuthLinkGuard.hasRecentExchange()) {
    final ctx = navigatorKey.currentContext;
    final nav = navigatorKey.currentState;
    if (ctx != null && ctx.mounted && nav != null) {
      spinner = DialogRoute<void>(
        context: ctx,
        barrierDismissible: false,
        builder: (_) => const PopScope(
          canPop: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
      unawaited(nav.push(spinner));
    }
  }
  final exchange = await AuthLinkGuard.waitForExchange(timeout: wait);
  // Only an exchange of the activation link itself counts.
  final exchangedUserId = exchange != null && exchange.path == '/activated'
      ? exchange.userId
      : null;
  if (spinner != null && spinner.isActive) {
    spinner.navigator?.removeRoute(spinner);
  }

  if (exchangedUserId != null) {
    if (_activationHandled.contains(exchangedUserId)) return;
    await ref.read(authStateProvider.notifier).checkAuthStatus();
    final state = ref.read(authStateProvider);
    if (state is AuthAuthenticated && state.user.id == exchangedUserId) {
      _activationHandled.add(exchangedUserId);
      router.go(postAuthRoute(ref.read(appFlavorProvider)));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final context = navigatorKey.currentContext;
      if (context == null || !context.mounted) return;
      final key = activationCelebrationKey(exchangedUserId);
      try {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getBool(key) ?? false) return;
        await prefs.setBool(key, true);
      } catch (_) {
        return;
      }
      if (!context.mounted) return;
      unawaited(showActivatedCelebration(context));
      return;
    }
  }
  // Sign out only when a link exchange made a session we are not keeping.
  // With no exchange, any session predates the link: leave it alone.
  if (exchange != null && exchange.path == '/activated') {
    await ref.read(authStateProvider.notifier).signOut();
  }
  router.go('/login');
  await Future<void>.delayed(const Duration(milliseconds: 400));
  final context = navigatorKey.currentContext;
  if (context != null && context.mounted) {
    showEmailVerifiedDialog(context);
  }
}

void showLinkExpiredDialog(BuildContext context) {
  final l10n = AppLocalizations.of(context);
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      icon: const Icon(
        Icons.link_off_rounded,
        color: AppColors.brandPurple,
        size: 56,
      ),
      title: Center(child: Text(l10n.linkExpiredTitle)),
      content: Text(l10n.linkExpiredBody, textAlign: TextAlign.center),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.emailVerifiedOk),
        ),
      ],
    ),
  );
}

/// An activation or reset link that was already used or has expired. Nothing
/// is signed in or out: show the message, and send a signed-out user to login.
Future<void> handleLinkExpiredDeepLink(
  WidgetRef ref, {
  required GlobalKey<NavigatorState> navigatorKey,
  required GoRouter router,
}) async {
  if (ref.read(authStateProvider) is! AuthAuthenticated) {
    router.go('/login');
  }
  final context = navigatorKey.currentContext;
  if (context != null && context.mounted) {
    showLinkExpiredDialog(context);
  }
}
