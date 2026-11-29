import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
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

/// The activation email was tapped: the link signs a temporary session in.
/// Drop it, go to the login page and tell the user the account is active.
Future<void> handleEmailActivatedDeepLink(
  WidgetRef ref, {
  required GlobalKey<NavigatorState> navigatorKey,
  required GoRouter router,
}) async {
  await ref.read(authStateProvider.notifier).signOut();
  router.go('/login');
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
