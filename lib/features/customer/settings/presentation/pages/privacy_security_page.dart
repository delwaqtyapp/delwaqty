import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/domain/enums/user_type.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/settings/data/phone_sharing_repository.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// Whether this phone holds a fingerprint-locked saved session for the
/// signed-in account (the server flag is no longer the source of truth).
final _fingerprintOnProvider = FutureProvider.autoDispose<bool>((ref) async {
  final user = ref.watch(authStateProvider).whenOrNull(authenticated: (u) => u);
  if (user == null) return false;
  try {
    return await ref.read(savedSessionStoreProvider).isSaved(user.id);
  } catch (_) {
    return false;
  }
});

class PrivacySecurityPage extends ConsumerWidget {
  const PrivacySecurityPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final cs = context.colorScheme;
    final isBiometricEnabled = ref.watch(_fingerprintOnProvider).value ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.privacySecurity),
        leading: IconButton(
          tooltip: l10n.back,
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildSection(
            context,
            title: l10n.security,
            children: [
              _buildNavTile(
                context,
                icon: Icons.lock_outline_rounded,
                title: l10n.changePassword,
                onTap: () => context.push('/settings/change-password'),
              ),
              _buildDivider(cs),
              _buildNavTile(
                context,
                icon: Icons.fingerprint_rounded,
                title: l10n.fingerprintLogin,
                subtitle: l10n.fingerprintLoginDescription,
                trailingWidget: _StatusPill(
                  label: isBiometricEnabled ? l10n.active : l10n.inactive,
                  isActive: isBiometricEnabled,
                ),
                onTap: () async {
                  await context.push('/settings/fingerprint-login');
                  ref.invalidate(_fingerprintOnProvider);
                },
              ),
              _buildDivider(cs),
              _buildNavTile(
                context,
                icon: Icons.history_rounded,
                title: l10n.loginActivity,
                onTap: () => context.push('/settings/login-activity'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _buildSection(
            context,
            title: l10n.privacy,
            children: [
              _buildNavTile(
                context,
                icon: Icons.location_on_outlined,
                title: l10n.locationSharing,
                onTap: () => context.push('/settings/location-sharing'),
              ),
              _buildDivider(cs),
              _buildNavTile(
                context,
                icon: Icons.notifications_outlined,
                title: l10n.notificationPreferences,
                onTap: () => context.push('/settings/notification-preferences'),
              ),
              _buildDivider(cs),
              _buildSharingTile(context, ref, l10n, cs),
              _buildDivider(cs),
              _buildNavTile(
                context,
                icon: Icons.storage_outlined,
                title: l10n.dataPrivacy,
                onTap: () => context.push('/settings/data-privacy'),
              ),
            ],
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  /// Number sharing (640/644). One switch for both sides of an order; only
  /// the wording follows the role, because everyone chooses for themselves.
  Widget _buildSharingTile(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    ColorScheme cs,
  ) {
    final sharing = ref.watch(sharePhoneDuringOrdersProvider);
    final value = sharing.value ?? false;
    final failed = sharing.hasError;
    final role = ref
        .watch(authStateProvider)
        .whenOrNull(authenticated: (u) => u.role);
    // 1495: 'captain' is not a users.role value, and the delivery captains
    // (UserType.delivery) open this same settings module from the driver
    // shell - they were getting the customer wording on their own row.
    final isCaptain =
        role == UserType.driver.code || role == UserType.delivery.code;

    Future<void> toggle() async {
      try {
        await ref
            .read(phoneSharingRepositoryProvider)
            .setShareDuringOrders(!value);
        ref.invalidate(sharePhoneDuringOrdersProvider);
      } catch (_) {
        // The switch reads the stored value, so a failed write leaves it where
        // it was; say so instead of silently reverting.
        if (context.mounted) {
          context.showAppSnackBar(l10n.somethingWentWrong);
        }
      }
    }

    return _buildNavTile(
      context,
      icon: Icons.phone_iphone_rounded,
      title: isCaptain
          ? l10n.captainSharePhoneSetting
          : l10n.sharePhoneWithCaptain,
      subtitle: failed
          ? l10n.somethingWentWrong
          : (isCaptain
                ? l10n.captainSharePhoneSettingSubtitle
                : l10n.sharePhoneWithCaptainSubtitle),
      // A failed read must not look like "off": offer a retry instead of a
      // switch showing a state nobody verified.
      trailingWidget: failed
          ? IconButton(
              tooltip: l10n.tryAgain,
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => ref.invalidate(sharePhoneDuringOrdersProvider),
            )
          : Switch.adaptive(
              value: value,
              onChanged: sharing.isLoading ? null : (_) => toggle(),
            ),
      onTap: () {
        if (!sharing.isLoading && !failed) toggle();
      },
    );
  }

  Widget _buildSection(
    BuildContext context, {
    required String title,
    required List<Widget> children,
  }) {
    final cs = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, bottom: 10),
          child: Row(
            children: [
              Container(
                width: 4,
                height: 16,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.brandPurple, AppColors.brandViolet],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                title,
                style: context.textTheme.titleSmall?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        Material(
          color: cs.surfaceContainerLowest,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
          ),
          child: Column(children: children),
        ),
      ],
    );
  }

  Widget _buildNavTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? trailingWidget,
    required VoidCallback onTap,
  }) {
    final cs = context.colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: cs.primary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: cs.primary, size: 20),
      ),
      title: Text(
        title,
        style: context.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: subtitle != null || trailingWidget != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: context.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                if (trailingWidget != null) ...[
                  const SizedBox(height: 6),
                  trailingWidget,
                ],
              ],
            )
          : null,
      trailing: Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
      onTap: onTap,
    );
  }

  Widget _buildDivider(ColorScheme cs) {
    return Divider(
      height: 1,
      indent: 66,
      endIndent: 16,
      color: cs.outlineVariant.withValues(alpha: 0.35),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.isActive});

  final String label;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final color = isActive ? AppColors.successLight : cs.onSurfaceVariant;
    final bg = isActive
        ? AppColors.successLight.withValues(alpha: 0.12)
        : cs.surfaceContainerHighest.withValues(alpha: 0.7);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: context.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
