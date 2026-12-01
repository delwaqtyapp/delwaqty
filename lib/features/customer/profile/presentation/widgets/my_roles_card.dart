import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/_shared/roles/my_roles.dart';
import 'package:delwaqty/features/customer/profile/presentation/widgets/profile_sections.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// "Your accounts": shown only when an owner gave the user another role.
/// Switching is done by opening the other Delwaqty app and signing in with the
/// same account; this card says so in plain words and shows which account.
/// Hidden while loading, for guests, on error and when there is no extra role.
class MyRolesCard extends ConsumerWidget {
  const MyRolesCard({super.key, required this.account});

  /// The email or phone the user signs in with.
  final String? account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roles = ref.watch(myRolesProvider).value ?? MyRoles.none;
    if (!roles.hasExtra) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final cs = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: ProfileSectionCard(
        title: l10n.myRolesTitle,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Text(
              l10n.myRolesExplain,
              style: context.textTheme.bodyMedium,
            ),
          ),
          if (account != null && account!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      l10n.myRolesSignInWith,
                      style: context.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        account!,
                        style: context.textTheme.bodyMedium?.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          for (final role in [roles.primary!, ...roles.extra])
            ProfileSectionTile(
              showChevron: false,
              icon: _icon(role),
              color: cs.primary,
              title: _roleLabel(role, l10n),
              subtitle: role == roles.primary
                  ? l10n.myRolesMainAccount
                  : role == 'merchant'
                  ? l10n.myRolesOpenAppStore(_appName(role, l10n))
                  : l10n.myRolesOpenApp(_appName(role, l10n)),
            ),
        ],
      ),
    );
  }

  static IconData _icon(String role) {
    switch (role) {
      case 'driver':
      case 'delivery':
        return Icons.local_shipping_outlined;
      case 'merchant':
      case 'provider':
        return Icons.storefront_outlined;
      default:
        return Icons.person_outline_rounded;
    }
  }

  static String _roleLabel(String role, AppLocalizations l10n) {
    switch (role) {
      case 'driver':
        return l10n.driver;
      case 'delivery':
        return l10n.delivery;
      case 'merchant':
        return l10n.merchant;
      case 'provider':
        return l10n.provider;
      default:
        return l10n.customer;
    }
  }

  /// Merchant and provider both live in the provider app; driver and delivery
  /// in the driver app (see postAuthRoute).
  static String _appName(String role, AppLocalizations l10n) {
    switch (role) {
      case 'driver':
      case 'delivery':
        return l10n.myRolesAppDriver;
      case 'merchant':
      case 'provider':
        return l10n.myRolesAppProvider;
      default:
        return l10n.myRolesAppCustomer;
    }
  }
}
