import 'package:flutter/material.dart';

import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

/// Returning-user card: "Welcome back, name", one big sign-in button, and a
/// small "Use password instead" link. Holds no secret, only the profile name.
class SavedAccountCard extends StatelessWidget {
  const SavedAccountCard({
    super.key,
    required this.account,
    required this.hasOthers,
    required this.enabled,
    required this.onPrimary,
    required this.onUsePassword,
    required this.onSwitch,
    required this.onRemove,
  });

  final SavedLoginAccount account;

  /// More than one account is saved: show "Switch account".
  final bool hasOthers;
  final bool enabled;
  final VoidCallback onPrimary;
  final VoidCallback onUsePassword;
  final VoidCallback onSwitch;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tone = AuthTone.of(context);
    final fingerprint = !account.needsSignIn;
    final primaryLabel = fingerprint
        ? l10n.signInWithFingerprint
        : (account.google ? l10n.authContinueWithGoogle : l10n.signIn);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.white.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 22),
            child: Column(
              children: [
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: PopupMenuButton<String>(
                    tooltip: l10n.removeAccount,
                    icon: const Icon(
                      Icons.more_vert_rounded,
                      color: AuthKit.hint,
                    ),
                    onSelected: (_) => onRemove(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'remove',
                        child: Text(l10n.removeFromThisPhone),
                      ),
                    ],
                  ),
                ),
                AccountAvatar(account: account, radius: 38),
                const SizedBox(height: 14),
                Text(
                  l10n.welcomeBackLabel,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AuthKit.hint,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  account.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AuthKit.ink,
                  ),
                ),
                const SizedBox(height: 22),
                if (!account.needsSignIn || !account.google)
                  AuthGradientButton(
                    onPressed: enabled ? onPrimary : null,
                    label: primaryLabel,
                    icon: fingerprint
                        ? Icons.fingerprint_rounded
                        : Icons.login_rounded,
                  )
                else
                  AuthWhiteButton(
                    label: primaryLabel,
                    leading: Image.asset(
                      'assets/branding/google_logo.png',
                      width: 26,
                      height: 26,
                    ),
                    onPressed: enabled ? onPrimary : null,
                  ),
                const SizedBox(height: 6),
                AuthLink(
                  l10n.usePasswordInstead,
                  onTap: onUsePassword,
                  size: 15,
                ),
              ],
            ),
          ),
        ),
        if (hasOthers) ...[
          const SizedBox(height: 14),
          Center(
            child: TextButton.icon(
              onPressed: enabled ? onSwitch : null,
              icon: Icon(Icons.swap_horiz_rounded, color: tone.title),
              label: Text(
                l10n.switchAccount,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: tone.title,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, required this.account, this.radius = 22});
  final SavedLoginAccount account;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.brandPurple.withValues(alpha: 0.14),
      child: Text(
        account.initial.toUpperCase(),
        style: TextStyle(
          fontSize: radius * 0.85,
          color: AppColors.brandPurple,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Bottom sheet of saved accounts: tap a row to switch, the three-dot menu
/// removes it, "Add another account" opens the normal login form.
Future<void> showSwitchAccountSheet(
  BuildContext context, {
  required List<SavedLoginAccount> accounts,
  required String activeId,
  required void Function(SavedLoginAccount) onSelect,
  required void Function(SavedLoginAccount) onRemove,
  required VoidCallback onAdd,
}) {
  final l10n = AppLocalizations.of(context);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                l10n.chooseSavedAccount,
                style: Theme.of(ctx).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
          ),
          for (final a in accounts)
            ListTile(
              minTileHeight: 60,
              leading: AccountAvatar(account: a),
              title: Text(
                a.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: a.displayName == a.label
                  ? null
                  : Text(a.label, textDirection: TextDirection.ltr),
              selected: a.userId == activeId,
              onTap: () {
                Navigator.pop(ctx);
                onSelect(a);
              },
              trailing: PopupMenuButton<String>(
                tooltip: l10n.removeAccount,
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (_) {
                  Navigator.pop(ctx);
                  onRemove(a);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'remove',
                    child: Text(l10n.removeFromThisPhone),
                  ),
                ],
              ),
            ),
          ListTile(
            minTileHeight: 56,
            leading: const CircleAvatar(child: Icon(Icons.add_rounded)),
            title: Text(l10n.addAnotherAccount),
            onTap: () {
              Navigator.pop(ctx);
              onAdd();
            },
          ),
        ],
      ),
    ),
  );
}
