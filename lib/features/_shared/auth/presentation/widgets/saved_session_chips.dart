import 'package:flutter/material.dart';

import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

/// Saved accounts as tappable chips at the top of the login screen.
/// A tap signs in with the fingerprint; the x removes the account.
class SavedSessionChips extends StatelessWidget {
  const SavedSessionChips({
    super.key,
    required this.accounts,
    required this.onTap,
    required this.onRemove,
    this.enabled = true,
  });

  final List<SavedLoginAccount> accounts;
  final void Function(SavedLoginAccount account) onTap;
  final void Function(SavedLoginAccount account) onRemove;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tone = AuthTone.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, bottom: 8),
          child: Text(
            l10n.savedAccountsTitle,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: tone.title,
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final a in accounts)
              _Chip(
                account: a,
                enabled: enabled,
                onTap: () => onTap(a),
                onRemove: () => onRemove(a),
              ),
          ],
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.account,
    required this.enabled,
    required this.onTap,
    required this.onRemove,
  });

  final SavedLoginAccount account;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48, maxWidth: 260),
      child: Material(
        color: Colors.white.withValues(alpha: 0.9),
        shape: StadiumBorder(
          side: BorderSide(
            color: AppColors.brandPurple.withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: enabled ? onTap : null,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 6, 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: AppColors.brandPurple.withValues(
                          alpha: 0.14,
                        ),
                        child: Text(
                          account.initial.toUpperCase(),
                          style: const TextStyle(
                            color: AppColors.brandPurple,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              account.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AuthKit.ink,
                              ),
                            ),
                            if (account.needsSignIn)
                              Text(
                                l10n.savedAccountNeedsPassword,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF8A6A00),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        account.needsSignIn
                            ? Icons.lock_outline_rounded
                            : Icons.fingerprint_rounded,
                        size: 20,
                        color: AppColors.brandPurple,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: l10n.removeAccount,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: enabled ? onRemove : null,
            ),
          ],
        ),
      ),
    );
  }
}
