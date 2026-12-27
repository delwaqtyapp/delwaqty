import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// The signed-out state of a captain screen: the sentence alone is a dead end -
/// a captain whose session expired mid-shift is told to sign in and given no
/// way to do it. Same shape as the financial centre and the access screen
/// (0039), with push so back returns to where they were. Every captain screen
/// that can render signed out uses this one gate, so the class cannot come
/// back one screen at a time.
class CaptainSignedOutGate extends StatelessWidget {
  const CaptainSignedOutGate({super.key, required this.l10n, this.message});

  final AppLocalizations l10n;

  /// What the captain loses by being signed out, when the screen has a better
  /// sentence than the generic one.
  final String? message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AppEmptyState(
        art: GenieKind.loginRequired,
        icon: Icons.lock_outline_rounded,
        title: l10n.loginRequired,
        message: message ?? l10n.pleaseLogIn,
        actionLabel: l10n.login,
        onAction: () => context.push('/login'),
      ),
    );
  }
}
