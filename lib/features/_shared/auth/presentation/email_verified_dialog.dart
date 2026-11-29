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

String activationCelebrationKey(String userId) =>
    'activation_celebration_shown_$userId';

/// The activation email was tapped. The link signs the member in (PKCE: only
/// the device that started the signup can finish the exchange). Wait for that
/// session, move into the app and celebrate once per account. When no session
/// arrives (link opened on another device, expired exchange), fall back to
/// the login page with the plain "account is active" dialog.
Future<void> handleEmailActivatedDeepLink(
  WidgetRef ref, {
  required GlobalKey<NavigatorState> navigatorKey,
  required GoRouter router,
  Duration retryEvery = const Duration(milliseconds: 1200),
  int maxTries = 8,
}) async {
  // The stream and the cold-start check can both deliver the same link.
  if (_activationRunning) return;
  _activationRunning = true;
  try {
    await _activate(
      ref,
      navigatorKey: navigatorKey,
      router: router,
      retryEvery: retryEvery,
      maxTries: maxTries,
    );
  } finally {
    _activationRunning = false;
  }
}

Future<void> _activate(
  WidgetRef ref, {
  required GlobalKey<NavigatorState> navigatorKey,
  required GoRouter router,
  required Duration retryEvery,
  required int maxTries,
}) async {
  for (var i = 0; i < maxTries; i++) {
    if (ref.read(authStateProvider) is AuthAuthenticated) break;
    await ref.read(authStateProvider.notifier).checkAuthStatus();
    if (ref.read(authStateProvider) is AuthAuthenticated) break;
    await Future<void>.delayed(retryEvery);
  }
  final state = ref.read(authStateProvider);
  if (state is AuthAuthenticated) {
    router.go(postAuthRoute(ref.read(appFlavorProvider)));
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final context = navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final key = activationCelebrationKey(state.user.id);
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
  // No session arrived: same as before, make sure nothing is left signed in.
  await ref.read(authStateProvider.notifier).signOut();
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
