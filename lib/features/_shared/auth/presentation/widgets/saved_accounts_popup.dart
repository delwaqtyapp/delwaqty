import 'package:flutter/material.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/_shared/auth/domain/saved_account.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

class SavedAccountChoice {
  const SavedAccountChoice(this.account, {this.remove = false});
  final SavedAccount account;
  final bool remove;
}

/// Transparent-barrier popup list anchored under [anchor] (the button's rect).
/// Shows identifiers only. Never receives or shows a password.
Future<SavedAccountChoice?> showSavedAccountsPopup({
  required BuildContext context,
  required Rect anchor,
  required List<SavedAccount> accounts,
}) {
  return showGeneralDialog<SavedAccountChoice>(
    context: context,
    barrierDismissible: true,
    barrierLabel: AppLocalizations.of(context).savedAccounts,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 150),
    transitionBuilder: (_, anim, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
      child: child,
    ),
    pageBuilder: (ctx, _, _) {
      final size = MediaQuery.of(ctx).size;
      const width = 280.0;
      final left = (anchor.right - width).clamp(12.0, size.width - width - 12);
      final top = anchor.bottom + 8;
      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: width,
            child: _Popup(accounts: accounts),
          ),
        ],
      );
    },
  );
}

class _Popup extends StatelessWidget {
  const _Popup({required this.accounts});
  final List<SavedAccount> accounts;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                child: Text(
                  l10n.savedAccountsHint,
                  style: const TextStyle(fontSize: 12, color: AuthKit.hint),
                ),
              ),
              for (final account in accounts)
                ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: AppColors.brandPurple.withValues(
                      alpha: 0.2,
                    ),
                    child: Text(
                      account.email.isEmpty
                          ? '?'
                          : account.email.substring(0, 1).toUpperCase(),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AuthKit.ink,
                      ),
                    ),
                  ),
                  title: Text(
                    account.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 14, color: AuthKit.ink),
                  ),
                  trailing: IconButton(
                    tooltip: l10n.removeAccount,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => Navigator.pop(
                      context,
                      SavedAccountChoice(account, remove: true),
                    ),
                  ),
                  onTap: () =>
                      Navigator.pop(context, SavedAccountChoice(account)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
