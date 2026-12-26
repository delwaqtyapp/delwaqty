import 'package:delwaqty/core/extensions/context_extensions.dart'
    show ContextExtensions, TrackedSnackBar;
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/core/utils/avatar_initial.dart';
import 'package:delwaqty/core/utils/identity_document_url.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_picker_sheet.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/presentation/providers/platform_intelligence_providers.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:delwaqty/features/admin/member_management/presentation/member_providers.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_capability_editor_page.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/admin_permission_picker.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/appointment_rights_section.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/extra_roles_section.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/permission_denials_section.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/permission_reach_section.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/verified_badge_section.dart';
import 'package:delwaqty/features/_shared/admin_registered_value_labels.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/shared/widgets/stat_card.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/shared/widgets/animated_feedback.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/admin/data/admin_role_assignment.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';

class MemberDrawer extends ConsumerWidget {
  const MemberDrawer({super.key, required this.memberId, this.onDismiss});

  final String memberId;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(memberOpsProfileProvider(memberId));
    final l10n = AppLocalizations.of(context);

    return profileAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => PremiumEmptyState(
        art: GenieKind.error,
        icon: Icons.error_outline,
        title: l10n.error,
        message: appErrorText(context, e),
      ),
      data: (profile) {
        if (profile == null) {
          return PremiumEmptyState(
            art: GenieKind.adminUsers,
            icon: Icons.person_off_rounded,
            title: l10n.memberNotFound,
            message: l10n.memberNotFoundMessage,
          );
        }
        final adapted = normalizeMemberOpsProfile(profile);
        final permissions =
            (adapted['permissions'] as Map<String, dynamic>?) ?? {};
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: _DrawerHeader(profile: adapted, onDismiss: onDismiss),
            ),
            const SliverToBoxAdapter(child: _OverviewSection()),
            SliverToBoxAdapter(child: _IdentitySection(profile: adapted)),
            SliverToBoxAdapter(
              child: _VerificationSection(
                memberId: memberId,
                permissions: permissions,
              ),
            ),
            SliverToBoxAdapter(
              child: VerifiedBadgeSection(
                memberId: memberId,
                role:
                    (adapted['basic'] as Map<String, dynamic>?)?['role']
                        as String? ??
                    '',
              ),
            ),
            SliverToBoxAdapter(child: _LocationSection(profile: adapted)),
            SliverToBoxAdapter(
              child: _ActivityTimelineSection(memberId: memberId),
            ),
            SliverToBoxAdapter(
              child: _OrdersSection(profile: adapted, memberId: memberId),
            ),
            SliverToBoxAdapter(child: _ServicesSection(profile: adapted)),
            SliverToBoxAdapter(
              child: _WalletFinancialsSection(memberId: memberId),
            ),
            SliverToBoxAdapter(
              child: _EarningsCommissionsSection(memberId: memberId),
            ),
            SliverToBoxAdapter(
              child: _ComplaintsSection(
                memberId: memberId,
                permissions: permissions,
              ),
            ),
            SliverToBoxAdapter(child: _SupportSection(memberId: memberId)),
            SliverToBoxAdapter(
              child: _SanctionsSection(
                memberId: memberId,
                permissions: permissions,
              ),
            ),
            SliverToBoxAdapter(child: _DocumentsSection(profile: adapted)),
            SliverToBoxAdapter(
              child: MemberAdminRoleAndPermissionsSection(
                memberId: memberId,
                profile: adapted,
              ),
            ),
            SliverToBoxAdapter(
              child: PermissionReachSection(memberId: memberId),
            ),
            SliverToBoxAdapter(
              child: PermissionDenialsSection(memberId: memberId),
            ),
            SliverToBoxAdapter(
              child: AppointmentRightsSection(memberId: memberId),
            ),
            SliverToBoxAdapter(
              child: _AdminActionsSection(
                memberId: memberId,
                profile: adapted,
                permissions: permissions,
                onDismiss: onDismiss,
              ),
            ),
            SliverToBoxAdapter(
              child: ExtraRolesSection(
                memberId: memberId,
                primaryRole:
                    (adapted['basic'] as Map<String, dynamic>?)?['role']
                        as String? ??
                    '',
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        );
      },
    );
  }
}

class _DrawerHeader extends StatelessWidget {
  const _DrawerHeader({required this.profile, this.onDismiss});

  final Map<String, dynamic> profile;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final basic = profile['basic'] as Map<String, dynamic>? ?? {};
    final region = profile['region'] as Map<String, dynamic>? ?? {};
    final name = basic['full_name'] as String? ?? l10n.unnamed;
    final email = basic['email'] as String? ?? '';
    final role = basic['role'] as String? ?? 'customer';
    final accountStatus = basic['account_status'] as String? ?? 'active';
    final verificationStatus =
        basic['verification_status'] as String? ?? 'unverified';
    final roleLabel = AdminRegisteredValueLabels.label(
      AdminRegisteredValueLabels.userRoles(l10n),
      role,
    );
    final verificationStatusLabel =
        AdminRegisteredValueLabels.userVerificationStatusLabel(
          l10n,
          verificationStatus,
        );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accountBadgeColors = _accountStatusBadgeColors(
      accountStatus,
      dark: isDark,
    );
    final verificationBadgeColors = _userVerificationBadgeColors(
      verificationStatus,
      dark: isDark,
    );
    final statusColor = accountBadgeColors.foreground;
    final badgeRowHeight = MediaQuery.textScalerOf(context).scale(11) * 1.4 + 6;
    final avatarUrl = basic['avatar_url'] as String?;
    final isOnline = basic['is_online'] as bool? ?? false;
    final lastSeenAt = basic['last_seen_at'] as String?;
    final regionLabel = region['hierarchical_label'] as String?;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(
          bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.3)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: statusColor.withValues(alpha: 0.15),
                backgroundImage: avatarUrl != null
                    ? NetworkImage(avatarUrl)
                    : null,
                child: avatarUrl == null
                    ? Text(
                        safeInitial(name),
                        style: TextStyle(
                          fontSize: 22,
                          color: statusColor,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      email,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (onDismiss != null)
                IconButton(
                  tooltip: l10n.close,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: onDismiss,
                ),
            ],
          ),
          const SizedBox(height: 10),
          // Two badge slots, each a floor rather than a fixed height. A label
          // that does not fit its slot at the current text scale takes a second
          // line and the slot grows by that line; it is never ellipsized,
          // because the cut lands on the word the chip exists to carry:
          // "مسؤول مد…" is the same prefix for محافظة / مركز / قرية / دولة, and
          // "الحساب فع…" no longer separates معطّل from موقوف or مقيّد. The price
          // is that a member whose role label is long carries a header one line
          // taller than one whose label is short, so the frames in
          // test/features/admin/member_management/goldens pin both cases -
          // member_drawer_longest_labels_* at 2x is the one that would have
          // caught the ellipsis.
          ConstrainedBox(
            key: const ValueKey('member-drawer-badge-block'),
            constraints: BoxConstraints(minHeight: badgeRowHeight * 2 + 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: badgeRowHeight),
                  child: Row(
                    children: [
                      Flexible(
                        child: _Badge(
                          label: roleLabel,
                          color: cs.primaryForeground,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: _Badge(
                          label: AdminRegisteredValueLabels.label(
                            AdminRegisteredValueLabels.accountStatuses(l10n),
                            accountStatus,
                          ),
                          color: accountBadgeColors.foreground,
                          backgroundColor: accountBadgeColors.background,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: badgeRowHeight),
                  child: Row(
                    children: [
                      Flexible(
                        child: _Badge(
                          label: verificationStatusLabel,
                          color: verificationBadgeColors.foreground,
                          backgroundColor: verificationBadgeColors.background,
                        ),
                      ),
                      if (isOnline) ...[
                        const SizedBox(width: 6),
                        Flexible(
                          child: _Badge(
                            label: l10n.onlineBadge,
                            color: AppColors.statusChipSuccessTextLight,
                            backgroundColor:
                                AppColors.statusChipSuccessFillLight,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (regionLabel != null && regionLabel.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: 14,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    regionLabel,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          if (lastSeenAt != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  Icons.access_time_rounded,
                  size: 14,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  l10n.lastSeenLabel(lastSeenAt),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

typedef _BadgeColors = ({Color foreground, Color background});

_BadgeColors _accountStatusBadgeColors(String status, {required bool dark}) =>
    switch (status) {
      'active' => _statusBadgeColors(
        textLight: AppColors.statusChipSuccessTextLight,
        fillLight: AppColors.statusChipSuccessFillLight,
        textDark: AppColors.statusChipSuccessTextDark,
        fillDark: AppColors.statusChipSuccessFillDark,
        dark: dark,
      ),
      'restricted' => _statusBadgeColors(
        textLight: AppColors.statusChipWarningTextLight,
        fillLight: AppColors.statusChipWarningFillLight,
        textDark: AppColors.statusChipWarningTextDark,
        fillDark: AppColors.statusChipWarningFillDark,
        dark: dark,
      ),
      'suspended' || 'banned' => _statusBadgeColors(
        textLight: AppColors.statusChipErrorTextLight,
        fillLight: AppColors.statusChipErrorFillLight,
        textDark: AppColors.statusChipErrorTextDark,
        fillDark: AppColors.statusChipErrorFillDark,
        dark: dark,
      ),
      _ => _statusBadgeColors(
        textLight: AppColors.statusChipNeutralTextLight,
        fillLight: AppColors.statusChipNeutralFillLight,
        textDark: AppColors.statusChipNeutralTextDark,
        fillDark: AppColors.statusChipNeutralFillDark,
        dark: dark,
      ),
    };

_BadgeColors _userVerificationBadgeColors(
  String status, {
  required bool dark,
}) => switch (status) {
  'approved' => _accountStatusBadgeColors('active', dark: dark),
  'pending' => _accountStatusBadgeColors('restricted', dark: dark),
  'rejected' => _accountStatusBadgeColors('rejected', dark: dark),
  _ => _accountStatusBadgeColors('unverified', dark: dark),
};

_BadgeColors _statusBadgeColors({
  required Color textLight,
  required Color fillLight,
  required Color textDark,
  required Color fillDark,
  required bool dark,
}) => (
  foreground: dark ? textDark : textLight,
  background: dark ? fillDark : fillLight,
);

class _Badge extends StatelessWidget {
  const _Badge({
    required this.label,
    required this.color,
    this.backgroundColor,
  });

  final String label;
  final Color color;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: backgroundColor ?? color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          // Two lines, and the row above grows to hold them: the longest
          // registered value in each slot does not fit one 320dp line at text
          // scale 2, and the ellipsis cut the distinguishing word rather than a
          // tail. softWrap stays on so the break is the label's own.
          maxLines: 2,
          softWrap: true,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w600,
            fontSize: 11,
          ),
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.label, required this.value, this.icon});

  final String label;
  final String value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: cs.onSurfaceVariant),
            const SizedBox(width: 6),
          ],
          Text(
            '$label: ',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: cs.onSurfaceVariant),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(fontWeight: FontWeight.w600),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _OverviewSection extends StatelessWidget {
  const _OverviewSection();

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}

class _IdentitySection extends StatelessWidget {
  const _IdentitySection({required this.profile});

  final Map<String, dynamic> profile;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final basic = profile['basic'] as Map<String, dynamic>? ?? {};
    final fullName = basic['full_name'] as String? ?? '-';
    final username = basic['username'] as String? ?? '-';
    final email = basic['email'] as String? ?? '-';
    final phone = basic['phone'] as String? ?? '-';
    final dob = basic['date_of_birth'] as String? ?? '-';
    final avatarUrl = basic['avatar_url'] as String? ?? '-';
    final idCardUrl = basic['id_card_url'] as String?;
    final tradeLicenseUrl = basic['trade_license_url'] as String?;
    final drivingLicenseUrl = basic['driving_license_url'] as String?;
    final userType = basic['user_type'] as String? ?? '-';
    final userTypeLabel = AdminRegisteredValueLabels.label(
      AdminRegisteredValueLabels.verificationUserTypes(l10n),
      userType,
    );
    final role = basic['role'] as String? ?? '-';
    final roleLabel = AdminRegisteredValueLabels.label(
      AdminRegisteredValueLabels.userRoles(l10n),
      role,
    );

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: const Icon(Icons.badge_outlined, size: 20),
        title: Text(l10n.identitySection),
        children: [
          _InfoTile(
            label: l10n.fullName,
            value: fullName,
            icon: Icons.person_outline,
          ),
          _InfoTile(
            label: l10n.username,
            value: username,
            icon: Icons.alternate_email,
          ),
          _InfoTile(
            label: l10n.email,
            value: email,
            icon: Icons.email_outlined,
          ),
          _InfoTile(
            label: l10n.phone,
            value: phone,
            icon: Icons.phone_outlined,
          ),
          _InfoTile(
            label: l10n.dateOfBirth,
            value: dob,
            icon: Icons.cake_outlined,
          ),
          _InfoTile(label: l10n.role, value: roleLabel),
          _InfoTile(label: l10n.userTypeLabel, value: userTypeLabel),
          _InfoTile(label: l10n.avatarUrl, value: avatarUrl),
          if (idCardUrl != null)
            _InfoTile(
              label: l10n.idCard,
              value: idCardUrl,
              icon: Icons.credit_card,
            ),
          if (tradeLicenseUrl != null)
            _InfoTile(
              label: l10n.tradeLicense,
              value: tradeLicenseUrl,
              icon: Icons.business_center_outlined,
            ),
          if (drivingLicenseUrl != null)
            _InfoTile(
              label: l10n.drivingLicense,
              value: drivingLicenseUrl,
              icon: Icons.drive_eta_outlined,
            ),
        ],
      ),
    );
  }
}

class _VerificationSection extends ConsumerWidget {
  const _VerificationSection({
    required this.memberId,
    required this.permissions,
  });

  final String memberId;
  final Map<String, dynamic> permissions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final verificationAsync = ref.watch(memberVerificationProvider(memberId));
    final canDecideVerification =
        permissions['can_decide_verification'] as bool? ?? false;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        // Glyphs on a dark card take primaryForeground; cs.primary is the
        // fill token and measured 2.96:1 here on the BUILD goldens.
        iconColor: cs.primaryForeground,
        leading: Icon(
          Icons.verified_user_outlined,
          size: 20,
          color: cs.primaryForeground,
        ),
        title: Text(l10n.verificationSection),
        children: [
          verificationAsync.when(
            loading: () => const ShimmerLoading(child: SizedBox(height: 60)),
            error: (e, _) => Text(
              l10n.failedToLoad,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            data: (attempt) {
              if (attempt == null) {
                return _InfoTile(
                  label: l10n.status,
                  value: l10n.noVerificationAttempts,
                );
              }
              final status = attempt['status'] as String? ?? 'pending';
              final statusLabel = AdminRegisteredValueLabels.label(
                AdminRegisteredValueLabels.attemptVerificationStatuses(l10n),
                status,
              );
              final attemptsCount =
                  (attempt['attempts_count'] as num?)?.toInt() ?? 0;
              final rejectionReason = attempt['rejection_reason'] as String?;
              final reviewedBy = attempt['reviewed_by'] as String?;
              final createdAt = attempt['created_at'] as String? ?? '-';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _InfoTile(label: l10n.status, value: statusLabel),
                  _InfoTile(
                    label: l10n.attempts,
                    value: attemptsCount.toString(),
                  ),
                  _InfoTile(label: l10n.submitted, value: createdAt),
                  if (reviewedBy != null && reviewedBy.isNotEmpty)
                    _InfoTile(label: l10n.reviewedBy, value: reviewedBy),
                  if (rejectionReason != null && rejectionReason.isNotEmpty)
                    _InfoTile(
                      label: l10n.rejectionReason,
                      value: rejectionReason,
                      icon: Icons.info_outline,
                    ),
                  // 611: a decided verification (approved) is final for this
                  // card - the RPC rejects a second decision, so hide the
                  // buttons instead of surfacing the error.
                  if (canDecideVerification &&
                      (status == 'pending' ||
                          status == 'under_review' ||
                          status == 'rejected')) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _runVerificationDecision(
                              context,
                              ref,
                              true,
                              wasRefused: status == 'rejected',
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.check_rounded, size: 16),
                                const SizedBox(height: 4),
                                SizedBox(
                                  width: double.infinity,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      l10n.approve,
                                      maxLines: 1,
                                      softWrap: false,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _runVerificationDecision(
                              context,
                              ref,
                              false,
                              wasRefused: status == 'rejected',
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.close_rounded, size: 16),
                                const SizedBox(height: 4),
                                SizedBox(
                                  width: double.infinity,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      l10n.reject,
                                      maxLines: 1,
                                      softWrap: false,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  /// Approve / reject a member verification through the moderation RPC.
  ///
  /// The previous implementation only showed a success snackbar and
  /// invalidated the providers: no RPC was ever called, so the buttons
  /// reported success while changing nothing in the database.
  Future<void> _runVerificationDecision(
    BuildContext context,
    WidgetRef ref,
    bool approve, {
    required bool wasRefused,
  }) async {
    final l10n = AppLocalizations.of(context);
    final reasonController = TextEditingController();

    final decision = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          approve ? l10n.approveVerification : l10n.rejectVerification,
        ),
        content: TextField(
          controller: reasonController,
          decoration: InputDecoration(
            labelText: approve && wasRefused
                ? l10n.reversalReasonRequired
                : l10n.reason,
            hintText: approve && wasRefused
                ? l10n.reversalReasonHint
                : approve
                ? l10n.approvalNote
                : l10n.rejectionReasonRequired,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          maxLines: 3,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('ok'),
            child: Text(approve ? l10n.approve : l10n.reject),
          ),
        ],
      ),
    );

    if (decision != 'ok' || !context.mounted) return;

    final reason = reasonController.text.trim();
    final reversal = approve && wasRefused;
    if ((!approve || reversal) && reason.isEmpty) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(
          content: Text(
            reversal
                ? l10n.reversalReasonRequired
                : l10n.rejectionReasonRequired,
          ),
        ),
      );
      return;
    }

    try {
      final client = ref.read(supabaseClientProvider);
      await client.rpc(
        'decide_user_verification',
        params: {
          'p_user_id': memberId,
          'p_decision': approve ? 'approve' : 'reject',
          'p_reason': reason.isEmpty ? null : reason,
        },
      );
      if (!context.mounted) return;
      ref.invalidate(memberVerificationProvider(memberId));
      ref.invalidate(memberOpsProfileProvider(memberId));
      showAnimatedSuccessToast(
        context,
        message: approve
            ? l10n.verificationApproved
            : l10n.verificationRejected,
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.verificationDecisionFailed)),
      );
    }
  }
}

class _LocationSection extends StatelessWidget {
  const _LocationSection({required this.profile});

  final Map<String, dynamic> profile;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final region = profile['region'] as Map<String, dynamic>? ?? {};
    final location = profile['location'] as Map<String, dynamic>? ?? {};
    final hierarchicalLabel = region['hierarchical_label'] as String? ?? '-';
    final governorate = region['governorate'] as String? ?? '-';
    final city = region['city'] as String? ?? '-';
    final latitude = location['latitude'] as num?;
    final longitude = location['longitude'] as num?;
    final lastLocationUpdate = location['updated_at'] as String?;
    final basic = profile['basic'] as Map<String, dynamic>? ?? {};
    final lastSeenAt = basic['last_seen_at'] as String? ?? '-';

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: const Icon(Icons.location_on_outlined, size: 20),
        title: Text(l10n.locationSection),
        children: [
          _InfoTile(
            label: l10n.region,
            value: hierarchicalLabel,
            icon: Icons.map_outlined,
          ),
          _InfoTile(label: l10n.governorate, value: governorate),
          _InfoTile(label: l10n.city, value: city),
          if (latitude != null && longitude != null)
            _InfoTile(
              label: l10n.coordinates,
              value:
                  '${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}',
              icon: Icons.my_location,
            ),
          if (lastLocationUpdate != null)
            _InfoTile(
              label: l10n.lastLocationUpdate,
              value: lastLocationUpdate,
            ),
          _InfoTile(
            label: l10n.lastSeen,
            value: lastSeenAt,
            icon: Icons.access_time,
          ),
        ],
      ),
    );
  }
}

class _ActivityTimelineSection extends ConsumerWidget {
  const _ActivityTimelineSection({required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final timelineAsync = ref.watch(memberTimelineProvider(memberId));
    final cs = Theme.of(context).colorScheme;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: const Icon(Icons.timeline_outlined, size: 20),
        title: Text(l10n.activityTimelineSection),
        children: [
          timelineAsync.when(
            loading: () => const ShimmerLoading(child: SizedBox(height: 120)),
            error: (e, _) => Text(
              l10n.failedToLoadTimeline,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            data: (events) {
              if (events.isEmpty) {
                return Text(
                  l10n.noEventsYet,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                );
              }
              return Column(
                children: events.take(20).map((e) {
                  final type = e['event_type'] as String? ?? '?';
                  final createdAt = e['created_at'] as String? ?? '';
                  final detail = e['detail'] as Map<String, dynamic>? ?? {};
                  final description =
                      detail['description'] as String? ??
                      detail['reason'] as String? ??
                      '';
                  return _TimelineEventTile(
                    type: type,
                    description: description,
                    timestamp: createdAt,
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TimelineEventTile extends StatelessWidget {
  const _TimelineEventTile({
    required this.type,
    required this.description,
    required this.timestamp,
  });

  final String type;
  final String description;
  final String timestamp;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final icon = _eventIcon(type);
    final color = _eventColor(type);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 14, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  type,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (description.isNotEmpty)
                  Text(
                    description,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                Text(
                  timestamp,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  IconData _eventIcon(String type) {
    final t = type.toLowerCase();
    if (t.contains('sanction')) return Icons.gavel_rounded;
    if (t.contains('ban')) return Icons.block;
    if (t.contains('reward')) return Icons.card_giftcard_rounded;
    if (t.contains('order')) return Icons.receipt_long_rounded;
    if (t.contains('complaint')) return Icons.warning_amber_rounded;
    if (t.contains('wallet') || t.contains('transaction')) {
      return Icons.account_balance_wallet_outlined;
    }
    if (t.contains('verification')) return Icons.verified_user_outlined;
    if (t.contains('registration') || t.contains('register')) {
      return Icons.person_add_rounded;
    }
    if (t.contains('profile')) return Icons.person_outline;
    if (t.contains('admin')) return Icons.admin_panel_settings_outlined;
    return Icons.circle;
  }

  Color _eventColor(String type) {
    final t = type.toLowerCase();
    if (t.contains('ban')) return Colors.red;
    if (t.contains('sanction')) return Colors.orange;
    if (t.contains('reward')) return Colors.green;
    if (t.contains('order')) return Colors.blue;
    if (t.contains('complaint')) return Colors.amber;
    if (t.contains('wallet') || t.contains('transaction')) {
      return Colors.teal;
    }
    if (t.contains('verification')) return Colors.purple;
    return Colors.grey;
  }
}

class _OrdersSection extends ConsumerWidget {
  const _OrdersSection({required this.profile, required this.memberId});

  final Map<String, dynamic> profile;
  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final basic = profile['basic'] as Map<String, dynamic>? ?? {};
    final role = basic['role'] as String? ?? 'customer';
    final financials = profile['financials'] as Map<String, dynamic>? ?? {};
    final ordersCount = (financials['orders_count'] as num?)?.toInt() ?? 0;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: const Icon(Icons.receipt_long_rounded, size: 20),
        title: Text(_sectionTitle(l10n, role)),
        children: [
          ref
              .watch(memberOrdersProvider(memberId))
              .when(
                loading: () =>
                    const ShimmerLoading(child: SizedBox(height: 100)),
                error: (e, _) => Text(
                  l10n.failedToLoad,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                data: (orders) {
                  if (orders.isEmpty) {
                    return Text(
                      l10n.noOrdersFound,
                      style: Theme.of(context).textTheme.bodySmall,
                    );
                  }
                  final completed = orders
                      .where((o) => o['status'] == 'completed')
                      .length;
                  final cancelled = orders
                      .where((o) => o['status'] == 'cancelled')
                      .length;
                  final pending = orders
                      .where((o) => o['status'] == 'pending')
                      .length;
                  final totalSpending = orders.fold<double>(
                    0,
                    (sum, o) =>
                        sum + ((o['total_amount'] as num?)?.toDouble() ?? 0),
                  );
                  return Column(
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          StatCard(
                            title: l10n.total,
                            value: ordersCount.toString(),
                            icon: Icons.receipt_long_rounded,
                            color: context.colorScheme.primaryForeground,
                          ),
                          StatCard(
                            title: l10n.completed,
                            value: completed.toString(),
                            icon: Icons.check_circle_outline,
                            color: Colors.green,
                          ),
                          StatCard(
                            title: l10n.cancelled,
                            value: cancelled.toString(),
                            icon: Icons.cancel_outlined,
                            color: Colors.red,
                          ),
                          StatCard(
                            title: l10n.pending,
                            value: pending.toString(),
                            icon: Icons.pending_outlined,
                            color: Colors.orange,
                          ),
                          StatCard(
                            title: l10n.totalSpending,
                            value: totalSpending.toStringAsFixed(2),
                            icon: Icons.payments_outlined,
                            color: Colors.teal,
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
        ],
      ),
    );
  }

  String _sectionTitle(AppLocalizations l10n, String role) {
    return switch (role) {
      'driver' => l10n.deliveriesSection,
      'merchant' => l10n.merchantOrdersSection,
      'provider' => l10n.jobsSection,
      _ => l10n.ordersRequestsSection,
    };
  }
}

class _ServicesSection extends StatelessWidget {
  const _ServicesSection({required this.profile});

  final Map<String, dynamic> profile;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final services = profile['services'] as Map<String, dynamic>? ?? {};
    final categories = services['categories'] as List? ?? [];
    final serviceArea = services['service_area'] as String? ?? '-';
    final rating = services['rating'] as num?;
    final responseRate = services['response_rate'] as num?;
    final completionRate = services['completion_rate'] as num?;
    final completedCount = (services['completed_count'] as num?)?.toInt() ?? 0;
    final cancelledCount = (services['cancelled_count'] as num?)?.toInt() ?? 0;
    final basic = profile['basic'] as Map<String, dynamic>? ?? {};
    final role = basic['role'] as String? ?? 'customer';

    if (role != 'provider' && role != 'merchant') {
      return const SizedBox.shrink();
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: const Icon(Icons.build_outlined, size: 20),
        title: Text(l10n.servicesSection),
        children: [
          if (categories.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: categories.map((c) {
                  return Chip(
                    label: Text(
                      c.toString(),
                      style: const TextStyle(fontSize: 11),
                    ),
                    visualDensity: VisualDensity.compact,
                  );
                }).toList(),
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StatCard(
                title: l10n.completed,
                value: completedCount.toString(),
                icon: Icons.check_circle_outline,
                color: Colors.green,
              ),
              StatCard(
                title: l10n.cancelled,
                value: cancelledCount.toString(),
                icon: Icons.cancel_outlined,
                color: Colors.red,
              ),
              if (rating != null)
                StatCard(
                  title: l10n.rating,
                  value: rating.toStringAsFixed(1),
                  icon: Icons.star_outline_rounded,
                  color: Colors.amber,
                ),
              if (responseRate != null)
                StatCard(
                  title: l10n.responseRate,
                  value: '${(responseRate * 100).toStringAsFixed(0)}%',
                  icon: Icons.speed_outlined,
                  color: Colors.blue,
                ),
              if (completionRate != null)
                StatCard(
                  title: l10n.completionRate,
                  value: '${(completionRate * 100).toStringAsFixed(0)}%',
                  icon: Icons.done_all_rounded,
                  color: Colors.teal,
                ),
            ],
          ),
          if (serviceArea != '-')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _InfoTile(
                label: l10n.serviceArea,
                value: serviceArea,
                icon: Icons.map_outlined,
              ),
            ),
        ],
      ),
    );
  }
}

class _WalletFinancialsSection extends ConsumerWidget {
  const _WalletFinancialsSection({required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final financialAsync = ref.watch(memberFinancialSummaryProvider(memberId));

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: const Icon(Icons.account_balance_wallet_outlined, size: 20),
        title: Text(l10n.walletFinancialsSection),
        children: [
          financialAsync.when(
            loading: () => const ShimmerLoading(child: SizedBox(height: 120)),
            error: (e, _) => Text(
              l10n.failedToLoadFinancials,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            data: (data) {
              if (data == null) {
                return Text(
                  l10n.noFinancialData,
                  style: Theme.of(context).textTheme.bodySmall,
                );
              }
              final wallet = data['wallet'] as Map<String, dynamic>? ?? {};
              // The live member_financial_summary RPC returns only
              // wallet{balance,currency} + ledger[] + commissions[] +
              // riders_driver{}. It never returned available/pending/
              // total_earned/total_withdrawn/total_commissions/
              // total_refunds/recent_transactions, so ten of the figures
              // below silently rendered 0.00 and the transaction list
              // never appeared. Everything is now DERIVED from the shapes
              // the function actually returns.
              final balance = (wallet['balance'] as num?)?.toDouble() ?? 0;
              final ledger = (data['ledger'] as List<dynamic>?) ?? const [];
              final commissions =
                  (data['commissions'] as List<dynamic>?) ?? const [];

              double totalOf(String kind) => ledger
                  .where((e) => (e['type'] as String? ?? '') == kind)
                  .fold<double>(
                    0,
                    (sum, e) => sum + ((e['amount'] as num?)?.toDouble() ?? 0),
                  );

              final credited = totalOf('credit');
              final debited = totalOf('debit');
              final available = balance;
              final pending = commissions
                  .where((e) => (e['status'] as String?) == 'pending')
                  .fold<double>(
                    0,
                    (sum, e) =>
                        sum + ((e['net_amount'] as num?)?.toDouble() ?? 0),
                  );
              final totalEarned = credited;
              final totalWithdrawn = debited;
              final totalRefunds = ledger
                  .where(
                    (e) => (e['reference_type'] as String? ?? '') == 'refund',
                  )
                  .fold<double>(
                    0,
                    (sum, e) => sum + ((e['amount'] as num?)?.toDouble() ?? 0),
                  );
              final totalCommissions = commissions.fold<double>(
                0,
                (sum, e) =>
                    sum + ((e['commission_amount'] as num?)?.toDouble() ?? 0),
              );
              final transactions = ledger;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StatCard(
                        title: l10n.balance,
                        value: balance.toStringAsFixed(2),
                        icon: Icons.account_balance_wallet_outlined,
                        color: Colors.green,
                      ),
                      StatCard(
                        title: l10n.availableStat,
                        value: available.toStringAsFixed(2),
                        icon: Icons.check_circle_outline,
                        color: Colors.teal,
                      ),
                      StatCard(
                        title: l10n.pending,
                        value: pending.toStringAsFixed(2),
                        icon: Icons.pending_outlined,
                        color: Colors.orange,
                      ),
                      StatCard(
                        title: l10n.totalEarned,
                        value: totalEarned.toStringAsFixed(2),
                        icon: Icons.trending_up_rounded,
                        color: Colors.blue,
                      ),
                      StatCard(
                        title: l10n.withdrawnStat,
                        value: totalWithdrawn.toStringAsFixed(2),
                        icon: Icons.money_off_rounded,
                        color: Colors.purple,
                      ),
                      StatCard(
                        title: l10n.commissionsStat,
                        value: totalCommissions.toStringAsFixed(2),
                        icon: Icons.receipt_long_rounded,
                        color: Colors.amber,
                      ),
                      StatCard(
                        title: l10n.refunds,
                        value: totalRefunds.toStringAsFixed(2),
                        icon: Icons.replay_rounded,
                        color: Colors.red,
                      ),
                    ],
                  ),
                  if (transactions.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      l10n.recentTransactions,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    ...transactions.take(10).map((t) {
                      final txType = t['type'] as String? ?? 'unknown';
                      final amount = (t['amount'] as num?)?.toDouble() ?? 0;
                      final txTimestamp = t['created_at'] as String? ?? '';
                      final source = t['reference_type'] as String? ?? '';
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          _txIcon(txType),
                          size: 16,
                          color: _txColor(txType),
                        ),
                        title: Text(
                          '$txType — $amount',
                          style: const TextStyle(fontSize: 13),
                        ),
                        subtitle: Text(
                          '$source $txTimestamp',
                          style: const TextStyle(fontSize: 11),
                        ),
                      );
                    }),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  IconData _txIcon(String type) {
    final t = type.toLowerCase();
    if (t.contains('credit') || t.contains('earned')) {
      return Icons.arrow_downward_rounded;
    }
    if (t.contains('debit') || t.contains('withdraw')) {
      return Icons.arrow_upward_rounded;
    }
    if (t.contains('commission')) return Icons.receipt_long_rounded;
    if (t.contains('refund')) return Icons.replay_rounded;
    return Icons.circle;
  }

  Color _txColor(String type) {
    final t = type.toLowerCase();
    if (t.contains('credit') || t.contains('earned')) return Colors.green;
    if (t.contains('debit') || t.contains('withdraw')) return Colors.red;
    if (t.contains('commission')) return Colors.amber;
    if (t.contains('refund')) return Colors.orange;
    return Colors.grey;
  }
}

class _EarningsCommissionsSection extends ConsumerWidget {
  const _EarningsCommissionsSection({required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final financialAsync = ref.watch(memberFinancialSummaryProvider(memberId));

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        // Keep the original font scale and allow the title to wrap only at
        // word boundaries. The full ExpansionTile row remains tappable.
        showTrailingIcon: false,
        title: Row(
          children: [
            const Icon(Icons.payments_outlined, size: 14),
            const SizedBox(width: 8),
            Expanded(child: Text(l10n.earningsCommissionsSection)),
            const SizedBox(width: 8),
            Builder(
              builder: (context) {
                final controller = ExpansibleController.of(context);
                return AnimatedBuilder(
                  animation: controller,
                  child: const Icon(Icons.expand_more, size: 14),
                  builder: (context, child) => AnimatedRotation(
                    turns: controller.isExpanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: child,
                  ),
                );
              },
            ),
          ],
        ),
        children: [
          financialAsync.when(
            loading: () => const ShimmerLoading(child: SizedBox(height: 80)),
            error: (e, _) => Text(
              l10n.failedToLoad,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            data: (data) {
              if (data == null) {
                return Text(
                  l10n.noEarningsData,
                  style: Theme.of(context).textTheme.bodySmall,
                );
              }
              // Derived from the commissions[] array the RPC really
              // returns (gross_amount / commission_rate /
              // commission_amount / net_amount / status) instead of the
              // flat top-level keys that were never in the response.
              final commissions =
                  (data['commissions'] as List<dynamic>?) ?? const [];
              double sumOf(String field) => commissions.fold<double>(
                0,
                (sum, e) => sum + ((e[field] as num?)?.toDouble() ?? 0),
              );

              final grossEarnings = sumOf('gross_amount');
              final commissionAmount = sumOf('commission_amount');
              final netEarnings = sumOf('net_amount');
              final paidEarnings = commissions
                  .where((e) => (e['status'] as String?) == 'paid')
                  .fold<double>(
                    0,
                    (sum, e) =>
                        sum + ((e['net_amount'] as num?)?.toDouble() ?? 0),
                  );
              final pendingEarnings = commissions
                  .where((e) => (e['status'] as String?) == 'pending')
                  .fold<double>(
                    0,
                    (sum, e) =>
                        sum + ((e['net_amount'] as num?)?.toDouble() ?? 0),
                  );
              final avgRate = commissions.isEmpty
                  ? 0.0
                  : commissions.fold<double>(
                          0,
                          (sum, e) =>
                              sum +
                              ((e['commission_rate'] as num?)?.toDouble() ?? 0),
                        ) /
                        commissions.length;
              final commissionRate = avgRate;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StatCard(
                    title: l10n.grossEarnings,
                    value: grossEarnings.toStringAsFixed(2),
                    icon: Icons.trending_up_rounded,
                    color: Colors.blue,
                  ),
                  StatCard(
                    title: l10n.commissionRate,
                    value: '${commissionRate.toStringAsFixed(0)}%',
                    icon: Icons.percent_rounded,
                    color: Colors.amber,
                  ),
                  StatCard(
                    title: l10n.commissionLabel,
                    value: commissionAmount.toStringAsFixed(2),
                    icon: Icons.receipt_long_rounded,
                    color: Colors.orange,
                  ),
                  StatCard(
                    title: l10n.netEarnings,
                    value: netEarnings.toStringAsFixed(2),
                    icon: Icons.account_balance_rounded,
                    color: Colors.green,
                  ),
                  StatCard(
                    title: l10n.pending,
                    value: pendingEarnings.toStringAsFixed(2),
                    icon: Icons.pending_outlined,
                    color: Colors.orange,
                  ),
                  StatCard(
                    title: l10n.paid,
                    value: paidEarnings.toStringAsFixed(2),
                    icon: Icons.check_circle_outline,
                    color: Colors.teal,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ComplaintsSection extends ConsumerWidget {
  const _ComplaintsSection({required this.memberId, required this.permissions});

  final String memberId;
  final Map<String, dynamic> permissions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final complaintsAsync = ref.watch(memberComplaintsProvider(memberId));

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: const Icon(Icons.warning_amber_rounded, size: 20),
        title: Text(l10n.complaintsSection),
        children: [
          complaintsAsync.when(
            loading: () => const ShimmerLoading(child: SizedBox(height: 100)),
            error: (e, _) => Text(
              l10n.failedToLoad,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            data: (complaints) {
              if (complaints.isEmpty) {
                return Text(
                  l10n.noComplaintsFound,
                  style: Theme.of(context).textTheme.bodySmall,
                );
              }
              final openCount = complaints
                  .where((c) => c['status'] == 'open')
                  .length;
              final resolvedCount = complaints
                  .where((c) => c['status'] == 'resolved')
                  .length;
              final escalatedCount = complaints
                  .where((c) => c['status'] == 'escalated')
                  .length;
              final urgentCount = complaints
                  .where((c) => c['priority'] == 'urgent')
                  .length;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StatCard(
                        title: l10n.total,
                        value: complaints.length.toString(),
                        icon: Icons.warning_amber_rounded,
                        color: Colors.amber,
                      ),
                      StatCard(
                        title: l10n.open,
                        value: openCount.toString(),
                        icon: Icons.radio_button_checked,
                        color: Colors.orange,
                      ),
                      StatCard(
                        title: l10n.resolvedStat,
                        value: resolvedCount.toString(),
                        icon: Icons.check_circle_outline,
                        color: Colors.green,
                      ),
                      StatCard(
                        title: l10n.escalated,
                        value: escalatedCount.toString(),
                        icon: Icons.trending_up_rounded,
                        color: Colors.red,
                      ),
                      StatCard(
                        title: l10n.urgent,
                        value: urgentCount.toString(),
                        icon: Icons.priority_high_rounded,
                        color: Colors.red.shade700,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.latestComplaints,
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  ...complaints.take(5).map((c) {
                    final category = c['category'] as String? ?? '-';
                    final priority = c['priority'] as String? ?? '-';
                    final status = c['status'] as String? ?? '-';
                    final createdAt = c['created_at'] as String? ?? '';
                    final assignedAdmin = c['assigned_admin_name'] as String?;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        _complaintPriorityIcon(priority),
                        size: 16,
                        color: _complaintPriorityColor(priority),
                      ),
                      title: Text(
                        '$category — $status',
                        style: const TextStyle(fontSize: 13),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '$priority Â· $createdAt${assignedAdmin != null ? ' Â· $assignedAdmin' : ''}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    );
                  }),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  IconData _complaintPriorityIcon(String priority) {
    return switch (priority) {
      'urgent' => Icons.priority_high_rounded,
      'high' => Icons.arrow_upward_rounded,
      'medium' => Icons.remove_rounded,
      _ => Icons.arrow_downward_rounded,
    };
  }

  Color _complaintPriorityColor(String priority) {
    return switch (priority) {
      'urgent' => Colors.red.shade700,
      'high' => Colors.orange,
      'medium' => Colors.amber,
      _ => Colors.green,
    };
  }
}

class _SupportSection extends ConsumerWidget {
  const _SupportSection({required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final roomsAsync = ref.watch(memberSupportRoomsProvider(memberId));

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: const Icon(Icons.chat_bubble_outline, size: 20),
        title: Text(l10n.supportSection),
        children: [
          roomsAsync.when(
            loading: () => const ShimmerLoading(child: SizedBox(height: 80)),
            error: (e, _) => Text(
              l10n.failedToLoad,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            data: (rooms) {
              if (rooms.isEmpty) {
                return Text(
                  l10n.noSupportConversations,
                  style: Theme.of(context).textTheme.bodySmall,
                );
              }
              final activeCount = rooms
                  .where((r) => r['status'] == 'active')
                  .length;
              final escalatedCount = rooms
                  .where((r) => r['escalation_status'] != null)
                  .length;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StatCard(
                        title: l10n.conversations,
                        value: rooms.length.toString(),
                        icon: Icons.chat_bubble_outline,
                        color: Colors.blue,
                      ),
                      StatCard(
                        title: l10n.activeStat,
                        value: activeCount.toString(),
                        icon: Icons.radio_button_checked,
                        color: Colors.green,
                      ),
                      StatCard(
                        title: l10n.escalated,
                        value: escalatedCount.toString(),
                        icon: Icons.trending_up_rounded,
                        color: Colors.orange,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...rooms.take(5).map((r) {
                    final roomTitle =
                        r['title'] as String? ?? l10n.supportSection;
                    final priority = r['priority'] as String? ?? 'normal';
                    final assignedAdmin = r['assigned_admin_name'] as String?;
                    final createdAt = r['created_at'] as String? ?? '';
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.chat_bubble_outline,
                        size: 16,
                        color: Colors.blue,
                      ),
                      title: Text(
                        roomTitle,
                        style: const TextStyle(fontSize: 13),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '$priority Â· $createdAt${assignedAdmin != null ? ' Â· $assignedAdmin' : ''}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    );
                  }),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SanctionsSection extends ConsumerStatefulWidget {
  const _SanctionsSection({required this.memberId, required this.permissions});

  final String memberId;
  final Map<String, dynamic> permissions;

  @override
  ConsumerState<_SanctionsSection> createState() => _SanctionsSectionState();
}

class _SanctionsSectionState extends ConsumerState<_SanctionsSection> {
  bool _isProcessing = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final sanctionsAsync = ref.watch(memberSanctionsProvider(widget.memberId));
    final canIssueSanction =
        widget.permissions['can_issue_sanction'] as bool? ?? false;
    final canRevokeSanction =
        widget.permissions['can_revoke_sanction'] as bool? ?? false;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: const Icon(Icons.gavel_rounded, size: 20),
        title: Text(l10n.sanctionsSection),
        children: [
          sanctionsAsync.when(
            loading: () => const ShimmerLoading(child: SizedBox(height: 100)),
            error: (e, _) => Text(
              l10n.failedToLoad,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            data: (sanctions) {
              if (sanctions.isEmpty) {
                return Text(
                  l10n.noSanctions,
                  style: Theme.of(context).textTheme.bodySmall,
                );
              }
              final active = sanctions
                  .where((s) => s['status'] == 'active')
                  .toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (active.isNotEmpty) ...[
                    Text(
                      l10n.activeSanctions,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    ...active.map(
                      (s) => _SanctionTile(
                        sanction: s,
                        canRevoke: canRevokeSanction,
                        onRevoked: () {
                          ref.invalidate(
                            memberSanctionsProvider(widget.memberId),
                          );
                        },
                      ),
                    ),
                  ],
                  if (sanctions.length > active.length) ...[
                    const SizedBox(height: 12),
                    Text(
                      l10n.history,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    ...sanctions
                        .where((s) => s['status'] != 'active')
                        .map(
                          (s) => _SanctionTile(
                            sanction: s,
                            canRevoke: false,
                            onRevoked: () {},
                          ),
                        ),
                  ],
                  if (canIssueSanction) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _isProcessing
                            ? null
                            : () => _showIssueSanctionDialog(context),
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: Text(l10n.issueSanction),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  void _showIssueSanctionDialog(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final reasonController = TextEditingController();
    String selectedType = 'warning';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(l10n.issueSanction),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selectedType,
                decoration: InputDecoration(
                  labelText: l10n.sanctionType,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                items: [
                  DropdownMenuItem(value: 'warning', child: Text(l10n.warning)),
                  DropdownMenuItem(value: 'fine', child: Text(l10n.fine)),
                  DropdownMenuItem(
                    value: 'suspension',
                    child: Text(l10n.suspension),
                  ),
                  DropdownMenuItem(
                    value: 'temporary_ban',
                    child: Text(l10n.temporaryBan),
                  ),
                  DropdownMenuItem(
                    value: 'permanent_ban',
                    child: Text(l10n.permanentBan),
                  ),
                ],
                onChanged: (v) => setDialogState(() => selectedType = v!),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                decoration: InputDecoration(
                  labelText: l10n.reasonRequired,
                  hintText: l10n.enterSanctionReason,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                maxLines: 3,
              ),
            ],
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            TextButton(
              onPressed: () {
                if (reasonController.text.trim().isEmpty) return;
                Navigator.of(ctx).pop();
                _issueSanction(selectedType, reasonController.text.trim());
              },
              child: Text(l10n.issue),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _issueSanction(String type, String reason) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _isProcessing = true);
    try {
      final client = ref.read(supabaseClientProvider);
      await client.rpc(
        'issue_sanction',
        params: {
          'p_member_id': widget.memberId,
          'p_sanction_type': type,
          'p_reason': reason,
        },
      );
      if (mounted) {
        ref.invalidate(memberSanctionsProvider(widget.memberId));
        ref.invalidate(memberOpsProfileProvider(widget.memberId));
        showAnimatedSuccessToast(context, message: l10n.sanctionIssued);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }
}

class _SanctionTile extends ConsumerStatefulWidget {
  const _SanctionTile({
    required this.sanction,
    required this.canRevoke,
    required this.onRevoked,
  });

  final Map<String, dynamic> sanction;
  final bool canRevoke;
  final VoidCallback onRevoked;

  @override
  ConsumerState<_SanctionTile> createState() => _SanctionTileState();
}

class _SanctionTileState extends ConsumerState<_SanctionTile> {
  bool _isRevoking = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final type = widget.sanction['sanction_type'] as String? ?? '?';
    final reason = widget.sanction['reason'] as String? ?? '';
    final issuedAt = widget.sanction['created_at'] as String? ?? '';
    final issuedBy = widget.sanction['issued_by_name'] as String?;
    final status = widget.sanction['status'] as String? ?? 'active';
    final expiry = widget.sanction['expires_at'] as String?;
    final sanctionId = widget.sanction['id'] as String? ?? '';

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.gavel_rounded,
            size: 16,
            color: status == 'active' ? Colors.orange : Colors.grey,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$type — $status',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (reason.isNotEmpty)
                  Text(
                    reason,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                Text(
                  '$issuedAt${issuedBy != null ? ' Â· ${l10n.issuedBy(issuedBy)}' : ''}${expiry != null ? ' Â· ${l10n.expiresIn(expiry)}' : ''}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 10,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (widget.canRevoke && status == 'active' && sanctionId.isNotEmpty)
            IconButton(
              icon: _isRevoking
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.undo_rounded, size: 16),
              onPressed: _isRevoking ? null : () => _confirmRevoke(),
              tooltip: l10n.revoke,
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }

  Future<void> _confirmRevoke() async {
    final l10n = AppLocalizations.of(context);
    final reasonController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.revokeSanction),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.revokeQuestion('${widget.sanction['sanction_type']}')),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              decoration: InputDecoration(
                labelText: l10n.reason,
                hintText: l10n.enterRevocationReason,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              maxLines: 2,
            ),
          ],
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(l10n.revoke),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      setState(() => _isRevoking = true);
      try {
        final client = ref.read(supabaseClientProvider);
        await client.rpc(
          'revoke_sanction',
          params: {
            'p_sanction_id': widget.sanction['id'],
            'p_reason': reasonController.text.isEmpty
                ? 'Revoked by admin'
                : reasonController.text,
          },
        );
        if (mounted) {
          widget.onRevoked();
          showAnimatedSuccessToast(context, message: l10n.sanctionRevoked);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(content: Text(appErrorText(context, e))),
          );
        }
      } finally {
        if (mounted) setState(() => _isRevoking = false);
      }
    }
  }
}

// One external document open at a time: a double tap must not fire two
// signing calls.
bool _memberDocumentOpening = false;

class _DocumentsSection extends StatelessWidget {
  const _DocumentsSection({required this.profile});

  final Map<String, dynamic> profile;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final basic = profile['basic'] as Map<String, dynamic>? ?? {};
    final documents = <Map<String, dynamic>>[];

    final idCardUrl = basic['id_card_url'] as String?;
    if (idCardUrl != null && idCardUrl.isNotEmpty) {
      documents.add({
        'type': l10n.idCard,
        'url': idCardUrl,
        'status': l10n.submitted,
      });
    }

    final tradeLicenseUrl = basic['trade_license_url'] as String?;
    if (tradeLicenseUrl != null && tradeLicenseUrl.isNotEmpty) {
      documents.add({
        'type': l10n.tradeLicense,
        'url': tradeLicenseUrl,
        'status': l10n.submitted,
      });
    }

    final drivingLicenseUrl = basic['driving_license_url'] as String?;
    if (drivingLicenseUrl != null && drivingLicenseUrl.isNotEmpty) {
      documents.add({
        'type': l10n.drivingLicense,
        'url': drivingLicenseUrl,
        'status': l10n.submitted,
      });
    }

    final profilePhotoUrl = basic['avatar_url'] as String?;
    if (profilePhotoUrl != null && profilePhotoUrl.isNotEmpty) {
      documents.add({
        'type': l10n.profilePhoto,
        'url': profilePhotoUrl,
        'status': l10n.submitted,
      });
    }

    if (documents.isEmpty) {
      return const SizedBox.shrink();
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: const Icon(Icons.folder_outlined, size: 20),
        title: Text(l10n.documentsSection),
        children: documents.map((doc) {
          final type = doc['type'] as String;
          final status = doc['status'] as String;
          return ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.description_outlined, size: 16),
            title: Text(type, style: const TextStyle(fontSize: 13)),
            subtitle: Text(status, style: const TextStyle(fontSize: 11)),
            trailing: IconButton(
              tooltip: l10n.openDetails,
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              onPressed: () async {
                if (_memberDocumentOpening) return;
                _memberDocumentOpening = true;
                try {
                  final stored = doc['url'] as String?;
                  if (stored == null || stored.isEmpty) return;
                  // Legacy rows hold a public URL; new rows hold an
                  // identity-documents storage path to sign on demand (S8).
                  final url = await resolveIdentityDocumentUrl(
                    Supabase.instance.client,
                    stored,
                  );
                  if (!context.mounted) return;
                  final uri = Uri.parse(url);
                  if (await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                } catch (e) {
                  if (context.mounted) {
                    context.showAppSnackBar(
                      appErrorText(context, e),
                      isError: true,
                    );
                  }
                } finally {
                  _memberDocumentOpening = false;
                }
              },
              visualDensity: VisualDensity.compact,
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _AdminActionsSection extends ConsumerStatefulWidget {
  const _AdminActionsSection({
    required this.memberId,
    required this.profile,
    required this.permissions,
    this.onDismiss,
  });

  final String memberId;
  final Map<String, dynamic> profile;
  final Map<String, dynamic> permissions;
  final VoidCallback? onDismiss;

  @override
  ConsumerState<_AdminActionsSection> createState() =>
      _AdminActionsSectionState();
}

class _AdminActionsSectionState extends ConsumerState<_AdminActionsSection> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    final canEditProfile =
        isOwner || (widget.permissions['can_edit_profile'] as bool? ?? false);
    final canDecideVerification =
        isOwner ||
        (widget.permissions['can_decide_verification'] as bool? ?? false);
    final canIssueSanction =
        isOwner || (widget.permissions['can_issue_sanction'] as bool? ?? false);
    final canRevokeSanction =
        isOwner ||
        (widget.permissions['can_revoke_sanction'] as bool? ?? false);
    final canRestrictAccount =
        isOwner ||
        (widget.permissions['can_restrict_account'] as bool? ?? false);
    final canSuspendAccount =
        isOwner ||
        (widget.permissions['can_suspend_account'] as bool? ?? false);
    final canDeleteAccount =
        isOwner || (widget.permissions['can_delete_account'] as bool? ?? false);
    final cs = Theme.of(context).colorScheme;

    final basic = widget.profile['basic'] as Map<String, dynamic>? ?? {};
    final accountStatus = basic['account_status'] as String? ?? 'active';

    final hasAnyAction =
        canEditProfile ||
        canDecideVerification ||
        canIssueSanction ||
        canRevokeSanction ||
        canRestrictAccount ||
        canSuspendAccount ||
        canDeleteAccount;

    if (!hasAnyAction) {
      return const SizedBox.shrink();
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: const Icon(Icons.admin_panel_settings_outlined, size: 20),
        title: Text(l10n.adminActionsSection),
        children: [
          if (canEditProfile)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.edit_outlined, size: 18),
              title: Text(
                l10n.editProfile,
                style: const TextStyle(fontSize: 13),
              ),
              onTap: () => _editProfile(),
            ),
          // 611: the RPC rejects a second decision, so offer the action
          // only while the verification is decidable (pending / rejected).
          if (canDecideVerification &&
              (basic['verification_status'] == 'pending' ||
                  basic['verification_status'] == 'rejected'))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.verified_user_outlined, size: 18),
              title: Text(
                l10n.verificationDecision,
                style: const TextStyle(fontSize: 13),
              ),
              onTap: () => _decideVerification(),
            ),
          if (canIssueSanction)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.gavel_rounded, size: 18),
              title: Text(
                l10n.issueSanction,
                style: const TextStyle(fontSize: 13),
              ),
              onTap: () => _issueSanction(),
            ),
          if (canRevokeSanction)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.undo_rounded, size: 18),
              title: Text(
                l10n.revokeSanction,
                style: const TextStyle(fontSize: 13),
              ),
              onTap: () => _revokeSanction(),
            ),
          if (canRestrictAccount && accountStatus == 'active')
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.block_outlined,
                size: 18,
                color: Colors.orange,
              ),
              title: Text(
                l10n.restrictAccount,
                style: const TextStyle(fontSize: 13, color: Colors.orange),
              ),
              onTap: () => _showAccountActionDialog(
                l10n.restrict,
                'restrict_account',
                Colors.orange,
              ),
            ),
          if (canSuspendAccount &&
              (accountStatus == 'active' || accountStatus == 'restricted'))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.pause_circle_outline,
                size: 18,
                color: Colors.red,
              ),
              title: Text(
                l10n.suspendAccount,
                style: const TextStyle(fontSize: 13, color: Colors.red),
              ),
              onTap: () => _showAccountActionDialog(
                l10n.suspend,
                'suspend_account',
                Colors.red,
              ),
            ),
          if (canRestrictAccount && accountStatus == 'restricted')
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.restore_rounded,
                size: 18,
                color: Colors.green,
              ),
              title: Text(
                l10n.restoreAccount,
                style: const TextStyle(fontSize: 13, color: Colors.green),
              ),
              onTap: () => _showAccountActionDialog(
                l10n.restore,
                'restore_account',
                Colors.green,
              ),
            ),
          if (canSuspendAccount && accountStatus == 'suspended')
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.restore_rounded,
                size: 18,
                color: Colors.green,
              ),
              title: Text(
                l10n.restoreAccount,
                style: const TextStyle(fontSize: 13, color: Colors.green),
              ),
              onTap: () => _showAccountActionDialog(
                l10n.restore,
                'restore_account',
                Colors.green,
              ),
            ),
          if (canDeleteAccount)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.delete_forever_outlined,
                size: 18,
                color: cs.error,
              ),
              title: Text(
                l10n.deleteAccount,
                style: TextStyle(fontSize: 13, color: cs.error),
              ),
              onTap: () => _showAccountActionDialog(
                l10n.delete,
                'delete_account',
                cs.error,
              ),
            ),
        ],
      ),
    );
  }

  void _showAccountActionDialog(
    String action,
    String actionKey,
    Color color,
  ) async {
    final l10n = AppLocalizations.of(context);
    if (actionKey == 'delete_account') {
      await _confirmDeletion();
      return;
    }

    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final controller = TextEditingController();
        return AlertDialog(
          title: Text(l10n.actionAccountTitle(action)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.actionConfirmMessage(action)),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                decoration: InputDecoration(
                  labelText: l10n.reasonRequired,
                  hintText: l10n.enterReason,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                maxLines: 3,
              ),
            ],
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(controller.text),
              style: TextButton.styleFrom(foregroundColor: color),
              child: Text(action),
            ),
          ],
        );
      },
    );

    if (reason == null || reason.trim().isEmpty || !mounted) return;

    try {
      final client = ref.read(supabaseClientProvider);
      if (actionKey == 'restore_account') {
        // F20: the button used to show "unsupported" and do nothing.
        // restore_user revokes the member's sanctions and restores the
        // account (server: MEMBER_MODERATE + region, reason required,
        // only for restricted/suspended members). The jsonb result
        // must be checked -- a false success is a failed restore.
        final res = await client.rpc(
          'restore_user',
          params: {'p_user_id': widget.memberId, 'p_reason': reason.trim()},
        );
        final ok = res is Map && res['success'] == true;
        if (!mounted) return;
        if (ok) {
          ref.invalidate(memberOpsProfileProvider(widget.memberId));
          ref.invalidate(memberOpsProvider);
          ref.invalidate(memberOpsCountProvider);
          showAnimatedSuccessToast(context, message: l10n.memberRestoreSuccess);
        } else {
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(content: Text(l10n.memberRestoreFailed)),
          );
        }
        return;
      }
      final sanctionType = actionKey == 'suspend_account'
          ? 'suspension'
          : 'warning';
      await client.rpc(
        'issue_sanction',
        params: {
          'p_member_id': widget.memberId,
          'p_sanction_type': sanctionType,
          'p_reason': reason.trim(),
        },
      );
      if (mounted) {
        ref.invalidate(memberOpsProfileProvider(widget.memberId));
        showAnimatedSuccessToast(
          context,
          message: l10n.accountActionCompleted(action),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  /// Edit Profile: owner or admin with MEMBER_MODERATE. Only full_name and
  /// phone are editable through admin_update_member_profile (057).
  Future<void> _editProfile() async {
    final l10n = AppLocalizations.of(context);
    final basic = widget.profile['basic'] as Map<String, dynamic>? ?? {};
    final nameController = TextEditingController(
      text: basic['full_name'] as String? ?? '',
    );
    final phoneController = TextEditingController(
      text: basic['phone'] as String? ?? '',
    );

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text(l10n.editProfile),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: InputDecoration(
                  labelText: l10n.fullName,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phoneController,
                decoration: InputDecoration(
                  labelText: l10n.phone,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.confirm),
            ),
          ],
        );
      },
    );

    if (result != true || !mounted) return;

    try {
      final client = ref.read(supabaseClientProvider);
      await client.rpc(
        'admin_update_member_profile',
        params: {
          'p_member_id': widget.memberId,
          'p_full_name': nameController.text.trim(),
          'p_phone': phoneController.text.trim(),
        },
      );
      if (mounted) {
        ref.invalidate(memberOpsProfileProvider(widget.memberId));
        showAnimatedSuccessToast(context, message: l10n.profileUpdated);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  /// Verification Decision: approve/reject via decide_user_verification (047).
  Future<void> _decideVerification() async {
    final l10n = AppLocalizations.of(context);
    // 1181: approving a member who is currently refused is a reversal, and a
    // reversal has to say why. The ordinary approval of a never-refused member
    // asks for nothing.
    final wasRefused =
        (widget.profile['basic']
            as Map<String, dynamic>?)?['verification_status'] ==
        'rejected';

    final result = await showDialog<({String decision, String reason})>(
      context: context,
      builder: (ctx) {
        final reasonController = TextEditingController();
        final isApprove = ValueNotifier<bool>(true);
        return AlertDialog(
          title: Text(l10n.verificationDecision),
          content: ValueListenableBuilder<bool>(
            valueListenable: isApprove,
            builder: (ctx, approve, _) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(
                        value: true,
                        label: Text(l10n.approveVerification),
                        icon: const Icon(Icons.check_rounded),
                      ),
                      ButtonSegment(
                        value: false,
                        label: Text(l10n.rejectVerification),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                    selected: {approve},
                    onSelectionChanged: (sel) {
                      isApprove.value = sel.first;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reasonController,
                    decoration: InputDecoration(
                      labelText: wasRefused && approve
                          ? l10n.reversalReasonRequired
                          : l10n.rejectionReasonRequired,
                      hintText: wasRefused && approve
                          ? l10n.reversalReasonHint
                          : l10n.rejectionReasonHint,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    maxLines: 3,
                  ),
                ],
              );
            },
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop((
                decision: isApprove.value ? 'approve' : 'reject',
                reason: reasonController.text.trim(),
              )),
              child: Text(l10n.confirm),
            ),
          ],
        );
      },
    );

    if (result == null || !mounted) return;
    final reversal = result.decision == 'approve' && wasRefused;
    if ((result.decision == 'reject' || reversal) && result.reason.isEmpty) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(
          content: Text(
            reversal
                ? l10n.reversalReasonRequired
                : l10n.rejectionReasonRequired,
          ),
        ),
      );
      return;
    }

    try {
      final client = ref.read(supabaseClientProvider);
      await client.rpc(
        'decide_user_verification',
        params: {
          'p_user_id': widget.memberId,
          'p_decision': result.decision,
          'p_reason': result.reason.isEmpty ? null : result.reason,
        },
      );
      if (mounted) {
        ref.invalidate(memberOpsProfileProvider(widget.memberId));
        showAnimatedSuccessToast(
          context,
          message: l10n.verificationDecisionSuccessful,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.verificationDecisionFailed)),
        );
      }
    }
  }

  /// Issue Sanction: warning / fine / suspension via issue_sanction (035).
  Future<void> _issueSanction() async {
    final l10n = AppLocalizations.of(context);
    final typeController = ValueNotifier<String>('warning');
    final reasonController = TextEditingController();
    final amountController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text(l10n.issueSanction),
          content: ValueListenableBuilder<String>(
            valueListenable: typeController,
            builder: (ctx, type, _) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: type,
                    decoration: InputDecoration(
                      labelText: l10n.sanctionType,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'warning',
                        child: Text(l10n.warning),
                      ),
                      DropdownMenuItem(value: 'fine', child: Text(l10n.fine)),
                      DropdownMenuItem(
                        value: 'suspension',
                        child: Text(l10n.suspension),
                      ),
                    ],
                    onChanged: (v) {
                      typeController.value = v ?? 'warning';
                    },
                  ),
                  const SizedBox(height: 12),
                  if (type == 'fine')
                    TextField(
                      controller: amountController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: l10n.fineAmount,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reasonController,
                    decoration: InputDecoration(
                      labelText: l10n.enterSanctionReason,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    maxLines: 3,
                  ),
                ],
              );
            },
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.confirm),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    final reason = reasonController.text.trim();
    if (reason.isEmpty) {
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l10n.reasonRequired)));
      return;
    }

    try {
      final client = ref.read(supabaseClientProvider);
      await client.rpc(
        'issue_sanction',
        params: {
          'p_member_id': widget.memberId,
          'p_sanction_type': typeController.value,
          'p_reason': reason,
          'p_amount': double.tryParse(amountController.text.trim()) ?? 0,
        },
      );
      if (mounted) {
        ref.invalidate(memberOpsProfileProvider(widget.memberId));
        showAnimatedSuccessToast(context, message: l10n.sanctionIssued);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  /// Revoke Sanction: pick the first active sanction via revoke_sanction (035).
  Future<void> _revokeSanction() async {
    final l10n = AppLocalizations.of(context);
    final activeSanctions =
        (widget.profile['active_sanctions'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const [];

    if (activeSanctions.isEmpty) {
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l10n.noActiveSanctions)));
      return;
    }

    final sanction = activeSanctions.first;
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final controller = TextEditingController();
        return AlertDialog(
          title: Text(l10n.revokeSanction),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.actionConfirmMessage(l10n.revokeSanction),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                decoration: InputDecoration(
                  labelText: l10n.reasonRequired,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                maxLines: 3,
              ),
            ],
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
              child: Text(l10n.confirm),
            ),
          ],
        );
      },
    );

    if (reason == null || reason.isEmpty || !mounted) return;

    try {
      final client = ref.read(supabaseClientProvider);
      await client.rpc(
        'revoke_sanction',
        params: {'p_sanction_id': sanction['id'], 'p_reason': reason},
      );
      if (mounted) {
        ref.invalidate(memberOpsProfileProvider(widget.memberId));
        showAnimatedSuccessToast(context, message: l10n.sanctionRevoked);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  /// Deletion: Owner deletes directly (no reason needed, permanent).
  /// Others submit a deletion request that requires owner approval.
  Future<void> _confirmDeletion() async {
    final l10n = AppLocalizations.of(context);
    final basic = widget.profile['basic'] as Map<String, dynamic>? ?? {};
    final memberEmail = basic['email'] as String? ?? '';
    final memberName = basic['full_name'] as String? ?? memberEmail;
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;

    if (isOwner) {
      final confirmed = await showAnimatedConfirmDialog(
        context,
        title: l10n.deleteAccount,
        message: l10n.ownerPermanentDeleteConfirm(memberName),
        confirmLabel: l10n.deleteNow,
        cancelLabel: l10n.cancel,
        icon: Icons.delete_forever_rounded,
        confirmColor: const Color(0xFFDC2626),
      );
      if (!confirmed || !mounted) return;

      try {
        final client = ref.read(supabaseClientProvider);
        await client.rpc(
          'owner_delete_member',
          params: {
            'p_member_id': widget.memberId,
            'p_reason': 'Deleted by owner from Admin Console',
          },
        );
        if (!mounted) return;
        ref.invalidate(memberOpsProvider);
        ref.invalidate(memberOpsCountProvider);
        ref.invalidate(memberOpsProfileProvider(widget.memberId));
        showAnimatedSuccessToast(
          context,
          title: l10n.accountDeleted,
          message: l10n.memberDeletedSuccessfully,
        );
        await Future<void>.delayed(const Duration(milliseconds: 900));
        if (!mounted) return;
        widget.onDismiss?.call();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showTrackedSnackBar(
            SnackBar(
              content: Text(appErrorText(context, e)),
              duration: const Duration(seconds: 5),
            ),
          );
        }
      }
      return;
    }

    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final reasonController = TextEditingController();
        return AlertDialog(
          title: Text(l10n.deleteAccount),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(l10n.deleteAccountMessage),
                if (memberEmail.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    l10n.memberEmailLabel(memberEmail),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: reasonController,
                  decoration: InputDecoration(
                    labelText: l10n.reasonRequired,
                    border: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                    ),
                  ),
                  maxLines: 3,
                ),
              ],
            ),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
              ),
              onPressed: () =>
                  Navigator.of(ctx).pop(reasonController.text.trim()),
              child: Text(l10n.submitDeletionRequest),
            ),
          ],
        );
      },
    );

    if (reason == null || reason.isEmpty || !mounted) return;

    try {
      final client = ref.read(supabaseClientProvider);
      await client.rpc(
        'request_member_deletion',
        params: {
          'p_member_id': widget.memberId,
          'p_confirmation_email': memberEmail.isNotEmpty ? memberEmail : '',
          'p_reason': reason,
        },
      );
      if (mounted) {
        ref.invalidate(memberOpsProfileProvider(widget.memberId));
        showAnimatedSuccessToast(
          context,
          message: l10n.deletionRequestSubmitted,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(appErrorText(context, e)),
            duration: const Duration(seconds: 5),
          ),
        );
      }
    }
  }
}

/// Normalizes the live `get_member_ops_profile` (migration 049) response into
/// the map shape the member drawer expects.
///
/// The RPC returns top-level keys `member`, `region.label`, `location`,
/// `last_seen`, `driver`, `merchants`, `providers`, `orders`, `rides`,
/// `bookings`, `wallet`, `financials`, `active_sanctions`, `complaints`,
/// `support`, `timeline`, and `permissions` with `can_view_*`/`can_moderate`.
///
/// The drawer was originally written against `get_member_profile` (035) which
/// returned `basic`, `region.hierarchical_label` and fine-grained action
/// permissions. This adapter produces `basic` from `member` and maps the
/// permission vocabulary so the existing widgets render real data.
Map<String, dynamic> normalizeMemberOpsProfile(Map<String, dynamic> profile) {
  final member = profile['member'] as Map<String, dynamic>? ?? {};
  final region = profile['region'] as Map<String, dynamic>? ?? {};
  final permissions = profile['permissions'] as Map<String, dynamic>? ?? {};
  final lastSeen = profile['last_seen'] as String?;

  final canModerate = permissions['can_moderate'] as bool? ?? false;

  final basic = {
    ...member,
    'last_seen_at': lastSeen,
    'is_online':
        lastSeen != null &&
        DateTime.now().difference(DateTime.parse(lastSeen)).inMinutes < 5,
  };

  final adaptedRegion = {
    ...region,
    'hierarchical_label': region['label'] ?? '-',
  };

  return {
    ...profile,
    'basic': basic,
    'region': adaptedRegion,
    'permissions': {
      'can_view_location': permissions['can_view_location'] ?? false,
      'can_view_chat': permissions['can_view_chat'] ?? false,
      'can_view_documents': permissions['can_view_documents'] ?? false,
      'can_moderate': canModerate,
      'can_decide_verification': canModerate,
      'can_issue_sanction': canModerate,
      'can_revoke_sanction': canModerate,
      'can_restrict_account': canModerate,
      'can_suspend_account': canModerate,
      'can_delete_account': canModerate,
      'can_edit_profile': false,
    },
  };
}

const List<({String role, IconData icon})> _kDrawerAdminRoles = [
  (role: 'country_admin', icon: Icons.public_rounded),
  (role: 'governorate_admin', icon: Icons.account_balance_rounded),
  (role: 'center_admin', icon: Icons.location_city_rounded),
  (role: 'village_admin', icon: Icons.holiday_village_rounded),
  (role: 'admin', icon: Icons.admin_panel_settings_rounded),
  (role: 'customer', icon: Icons.person_outline_rounded),
];

/// Whether a permission chip may be toggled. A non-admin member can never be
/// granted a permission from here (promotion is its own explicit step), but a
/// leftover grant stays revocable so it can be cleaned up after a demotion.
@visibleForTesting
bool canTogglePermission({required bool isAdmin, required bool isGranted}) =>
    isAdmin || isGranted;

@visibleForTesting
class MemberAdminRoleAndPermissionsSection extends ConsumerStatefulWidget {
  const MemberAdminRoleAndPermissionsSection({
    required this.memberId,
    required this.profile,
  });

  final String memberId;
  final Map<String, dynamic> profile;

  @override
  ConsumerState<MemberAdminRoleAndPermissionsSection> createState() =>
      MemberAdminRoleAndPermissionsSectionState();
}

class MemberAdminRoleAndPermissionsSectionState
    extends ConsumerState<MemberAdminRoleAndPermissionsSection> {
  bool _isUpdatingRole = false;
  bool _isUpdatingRegion = false;
  String? _togglingPermission;
  String? _localRoleOverride;
  String? _localRegionIdOverride;
  String? _localRegionLabelOverride;

  @override
  void didUpdateWidget(
    covariant MemberAdminRoleAndPermissionsSection oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.memberId != widget.memberId) {
      _localRoleOverride = null;
      _localRegionIdOverride = null;
      _localRegionLabelOverride = null;
    }
  }

  String _roleLabel(String role, AppLocalizations l10n) {
    return switch (role) {
      'owner' => l10n.ownerFullAccess,
      'super_admin' => l10n.superAdmin,
      'country_admin' => l10n.countryAdmin,
      'governorate_admin' => l10n.governorateAdmin,
      'center_admin' => l10n.centerAdmin,
      'village_admin' => l10n.villageAdmin,
      'admin' => l10n.roleAdmin,
      'driver' => l10n.driver,
      'merchant' => l10n.merchant,
      'provider' => l10n.chatOriginProvider,
      _ => l10n.customer,
    };
  }

  bool _isAdminRole(String role, String? userType) {
    return const {
          'admin',
          'owner',
          'super_admin',
          'country_admin',
          'governorate_admin',
          'center_admin',
          'village_admin',
        }.contains(role) ||
        userType == 'admin';
  }

  Future<void> _updateRole(String newRole) async {
    final l10n = AppLocalizations.of(context);
    final basic = widget.profile['basic'] as Map<String, dynamic>? ?? {};
    final email = (basic['email'] as String?)?.trim() ?? '';
    final identifier = email.isNotEmpty ? email : widget.memberId;

    // 1414: promotion carries its region. The same precedence the drawer's own
    // region card uses, so the role change and the region it lands in cannot
    // disagree; a member with no region sends null and the server refuses the
    // create with REGION_REQUIRED, which now has a sentence of its own.
    final regionMap = widget.profile['region'] as Map<String, dynamic>? ?? {};
    final regionId =
        ref.read(adminDetailProvider(widget.memberId)).value?.regionId ??
        (regionMap['region_id'] as String?) ??
        (basic['region_id'] as String?);

    setState(() => _isUpdatingRole = true);
    try {
      final client = ref.read(supabaseClientProvider);
      await assignAdminRole(
        client,
        email: identifier,
        role: newRole,
        regionId: regionId,
      );
      if (!mounted) return;
      setState(() => _localRoleOverride = newRole);
      ref.invalidate(memberOpsProfileProvider(widget.memberId));
      ref.invalidate(memberOpsProvider);
      ref.invalidate(adminsListProvider);
      ref.invalidate(adminDetailProvider(widget.memberId));
      ref.invalidate(adminPermissionsProvider(widget.memberId));
      ref.invalidate(memberPermissionReachesProvider(widget.memberId));
      // The reach card reads the grant rows directly, so a change made
      // through the picker has to reach it too; otherwise it keeps the
      // rows it cached when the drawer opened.
      ref.invalidate(memberPermissionReachesProvider(widget.memberId));
      showAnimatedSuccessToast(
        context,
        message: '${l10n.roleUpdated}: ${_roleLabel(newRole, l10n)}',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(adminActionErrorText(context, e))),
      );
    } finally {
      if (mounted) {
        setState(() => _isUpdatingRole = false);
      }
    }
  }

  Future<void> _pickAndAssignRegion(String? currentRegionId) async {
    final l10n = AppLocalizations.of(context);
    final region = await RegionPickerSheet.show(
      context,
      selectedRegionId: currentRegionId,
    );
    if (region == null || !mounted) return;

    final basic = widget.profile['basic'] as Map<String, dynamic>? ?? {};
    final email = (basic['email'] as String?)?.trim() ?? '';
    final identifier = email.isNotEmpty ? email : widget.memberId;
    final lang = Localizations.localeOf(context).languageCode;

    setState(() => _isUpdatingRegion = true);
    try {
      final client = ref.read(supabaseClientProvider);
      try {
        await client.rpc(
          'assign_admin_region',
          params: {
            'p_admin_id': widget.memberId,
            'p_region_id': region.id,
            'p_scope': 'descendants',
          },
        );
      } on PostgrestException {
        await client.rpc(
          'admin_assign_region_by_id',
          params: {
            'p_email': identifier,
            'p_region_id': region.id,
            'p_scope': 'descendants',
          },
        );
      }
      if (!mounted) return;
      setState(() {
        _localRegionIdOverride = region.id;
        _localRegionLabelOverride = region.displayName(lang);
      });
      ref.invalidate(memberOpsProfileProvider(widget.memberId));
      ref.invalidate(adminsListProvider);
      ref.invalidate(adminDetailProvider(widget.memberId));
      showAnimatedSuccessToast(
        context,
        message: '${l10n.regionSaved}: ${region.displayName(lang)}',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(adminActionErrorText(context, e))),
      );
    } finally {
      if (mounted) {
        setState(() => _isUpdatingRegion = false);
      }
    }
  }

  Future<void> _togglePermission(
    String permissionCode,
    bool currentlyGranted,
    String currentRole,
    String? userType, {
    required bool isOwner,
    required String? regionId,
  }) async {
    final l10n = AppLocalizations.of(context);
    // A delegate's grant is per area: the server needs the admin's area and
    // checks it against both admins' scopes. Say so plainly instead of
    // sending a call that cannot work.
    if (!isOwner && (regionId == null || regionId.isEmpty)) {
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l10n.permNeedAreaFirst)));
      return;
    }
    // The owner keeps today's behaviour (an unscoped grant). Revoking without
    // an area removes the permission in every area.
    final String? scope = isOwner ? null : regionId;
    setState(() => _togglingPermission = permissionCode);
    try {
      final client = ref.read(supabaseClientProvider);
      // Never promote as a side effect of a permission toggle. Making an
      // account an admin is its own explicit step (role chips, step 1).
      // Revoking stays allowed for a non-admin member: it only narrows
      // access, and it is how leftover grants get cleaned up after a
      // demotion.
      if (!canTogglePermission(
        isAdmin: _isAdminRole(currentRole, userType),
        isGranted: currentlyGranted,
      )) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(l10n.permissionNeedsAdminRoleFirst)),
        );
        return;
      }

      if (currentlyGranted) {
        await client.rpc(
          'revoke_admin_permission',
          params: {
            'p_admin_id': widget.memberId,
            'p_permission': permissionCode,
            'p_region_id': ?scope,
          },
        );
      } else {
        await client.rpc(
          'grant_admin_permission',
          params: {
            'p_admin_id': widget.memberId,
            'p_permission': permissionCode,
            'p_region_id': ?scope,
          },
        );
      }
      if (!mounted) return;
      ref.invalidate(adminPermissionsProvider(widget.memberId));
      ref.invalidate(memberOpsProfileProvider(widget.memberId));
      ref.invalidate(memberOpsProvider);
      ref.invalidate(adminsListProvider);
      showAnimatedSuccessToast(
        context,
        message: '${l10n.roleUpdated} ($permissionCode)',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(adminActionErrorText(context, e))),
      );
    } finally {
      if (mounted) {
        setState(() => _togglingPermission = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    final permsMap =
        (widget.profile['permissions'] as Map<String, dynamic>?) ?? {};
    final canModerate = permsMap['can_moderate'] as bool? ?? false;

    if (!isOwner && !canModerate) {
      return const SizedBox.shrink();
    }

    final cs = Theme.of(context).colorScheme;
    final basic = widget.profile['basic'] as Map<String, dynamic>? ?? {};
    final regionMap = widget.profile['region'] as Map<String, dynamic>? ?? {};
    final currentRole =
        _localRoleOverride ?? (basic['role'] as String? ?? 'customer');
    final userType = basic['user_type'] as String?;
    final isTargetOwner = currentRole == 'owner';

    final adminDetailAsync = ref.watch(adminDetailProvider(widget.memberId));
    final adminAccount = adminDetailAsync.value;

    final regionId =
        _localRegionIdOverride ??
        adminAccount?.regionId ??
        (regionMap['region_id'] as String?) ??
        (basic['region_id'] as String?);
    final rawRegionLabel =
        _localRegionLabelOverride ??
        adminAccount?.regionName ??
        (regionMap['hierarchical_label'] as String?);
    final regionLabel =
        (rawRegionLabel != null &&
            rawRegionLabel.isNotEmpty &&
            rawRegionLabel != '-')
        ? rawRegionLabel
        : null;

    final adminPermsAsync = ref.watch(
      adminPermissionsProvider(widget.memberId),
    );

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        initiallyExpanded: _isAdminRole(currentRole, userType),
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        leading: const Icon(
          Icons.admin_panel_settings_rounded,
          size: 20,
          color: Color(0xFF5B3DF0),
        ),
        title: Text(
          l10n.permissionDelegation,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          // Title stays on one line between the icon and the chevron:
          // large text scales are not applied to it (the subtitle and the
          // body below still scale).
          textScaler: TextScaler.noScaling,
        ),
        subtitle: Text(
          '${l10n.adminRole}: ${_roleLabel(currentRole, l10n)}${regionLabel != null ? ' • $regionLabel' : ''}',
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        ),
        children: [
          if (isTargetOwner)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                l10n.ownerFullAccess,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            )
          else ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                '1. ${l10n.adminRole}',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 8),
            if (_isUpdatingRole)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _kDrawerAdminRoles.map((item) {
                final selected = currentRole == item.role;
                return ChoiceChip(
                  avatar: Icon(
                    item.icon,
                    size: 15,
                    color: selected ? Colors.white : const Color(0xFF5B3DF0),
                  ),
                  label: Text(
                    _roleLabel(item.role, l10n),
                    // Chip labels never wrap and fade out when too long.
                    // Cap the text scale so "Governorate Admin" fits a
                    // 320dp row at large scales (same cap as the tiles).
                    textScaler: TextScaler.linear(
                      MediaQuery.textScalerOf(context)
                          .scale(1)
                          .clamp(1.0, 1.25),
                    ),
                  ),
                  selected: selected,
                  selectedColor: const Color(0xFF5B3DF0),
                  // The label style is merged from chipTheme.labelStyle, which
                  // is built from AppTextStyles.labelLarge - a const style with
                  // no family - so without this the label resolves to the engine
                  // default and these pills render in the platform font while
                  // everything around them is the app's. In the golden harness
                  // that default is Ahem, so the pills came out as boxes the
                  // first time a frame contained them.
                  labelStyle: TextStyle(
                    fontFamily: Theme.of(context)
                        .textTheme
                        .labelLarge
                        ?.fontFamily,
                    fontSize: 12,
                    color: selected ? Colors.white : cs.onSurface,
                    fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  ),
                  onSelected: _isUpdatingRole
                      ? null
                      : (_) {
                          if (!selected) {
                            _updateRole(item.role);
                          }
                        },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                '2. ${l10n.assignRegion}',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isUpdatingRegion
                        ? null
                        : () => _pickAndAssignRegion(regionId),
                    icon: _isUpdatingRegion
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.location_on_rounded, size: 18),
                    label: Text(
                      regionLabel ?? l10n.adminMgmtSelectRegion,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            if (regionId != null && regionId.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () {
                    ref.read(adminScopeRegionProvider.notifier).state =
                        regionId;
                    context.go('/admin');
                  },
                  icon: const Icon(Icons.dashboard_customize_rounded, size: 18),
                  label: Text(
                    '${l10n.adminCommandCenter}${regionLabel != null ? ' ($regionLabel)' : ''}',
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                '3. ${l10n.permissionDelegation}',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 8),
            adminPermsAsync.when(
              loading: () => const LinearProgressIndicator(),
              error: (_, _) => _buildPermissionChips(
                granted: const {},
                isOwner: isOwner,
                regionId: regionId,
                regionLabel: regionLabel,
                currentRole: currentRole,
                userType: userType,
                l10n: l10n,
              ),
              data: (permData) {
                final grants =
                    (permData['grants'] as List?)
                        ?.map((e) => e.toString())
                        .toSet() ??
                    <String>{};
                return _buildPermissionChips(
                  granted: grants,
                  isOwner: isOwner,
                  regionId: regionId,
                  regionLabel: regionLabel,
                  currentRole: currentRole,
                  userType: userType,
                  l10n: l10n,
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPermissionChips({
    required Set<String> granted,
    required bool isOwner,
    required String? regionId,
    String? regionLabel,
    required String currentRole,
    required String? userType,
    required AppLocalizations l10n,
  }) {
    final isAdmin = _isAdminRole(currentRole, userType);
    final cs = Theme.of(context).colorScheme;
    final hintStyle = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!isAdmin) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.d12,
              vertical: AppSpacing.d8,
            ),
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.info_outline_rounded,
                    size: AppSpacing.d16,
                    color: cs.primaryForeground,
                  ),
                ),
                const SizedBox(width: AppSpacing.d8),
                Expanded(
                  child: Text(
                    l10n.permissionGrantNeedsAdminRoleHint,
                    style: hintStyle,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.d8),
        ],
        AdminPermissionPicker(
          granted: granted,
          isOwner: isOwner,
          busyCode: _togglingPermission,
          // A non-admin member can never be granted a permission here, so
          // those rows are disabled up front. Rows for already granted
          // permissions stay usable so leftover grants can be revoked.
          canChange: (code, isGranted) =>
              canTogglePermission(isAdmin: isAdmin, isGranted: isGranted),
          onChanged: (code, value) => _togglePermission(
            code,
            !value,
            currentRole,
            userType,
            isOwner: isOwner,
            regionId: regionId,
          ),
        ),
        if (isAdmin || isOwner)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MemberCapabilityEditorPage(
                    memberId: widget.memberId,
                    memberName:
                        ((widget.profile['basic'] as Map?)?['full_name']
                            as String?) ??
                        '',
                    role: currentRole,
                    isAdmin: isAdmin,
                    regionId: regionId,
                    regionLabel: regionLabel,
                  ),
                ),
              ),
              icon: const Icon(Icons.tune_rounded, size: AppSpacing.d16),
              label: Text(l10n.capEditorOpen),
            ),
          ),
      ],
    );
  }
}

/// One permission chip. Four visibly distinct states (review #315 v2.1):
///  * ungranted, enabled: outlined, normal label;
///  * ungranted, disabled: flat grey fill, dashed-feel thin outline, label at
///    the stronger disabled colour (>= 4.5:1 against its fill);
///  * granted, enabled: solid primary fill, white label, check;
///  * granted, disabled (a change is in flight, or revoke is locked): the same
///    primary hue but muted, with a lock-style border, so it never reads as
///    "ungranted".
class MemberPermissionChip extends StatelessWidget {
  const MemberPermissionChip({
    super.key,
    required this.label,
    required this.isGranted,
    required this.enabled,
    this.isBusy = false,
    this.onToggle,
  });

  final String label;
  final bool isGranted;
  final bool enabled;
  final bool isBusy;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final Color fill;
    final Color labelColor;
    Color onFill = Colors.white;
    final BorderSide side;
    if (isGranted) {
      // White label on a fill that is darkened until white reads >= 4.5:1,
      // in both themes (review #315 v2.2: the per-fill picker chose near-black
      // on the light purple).
      final solid = memberChipGrantedFill(cs.primary);
      fill = enabled
          ? solid
          : memberChipGrantedFill(
              Color.lerp(
                solid,
                AppColors.memberPermissionChipDisabledTint,
                0.3,
              )!,
            );
      labelColor = Colors.white;
      side = enabled
          ? BorderSide(color: solid)
          : BorderSide(color: cs.onSurface.withValues(alpha: 0.7), width: 1.5);
    } else if (enabled) {
      fill = Colors.transparent;
      labelColor = cs.onSurface;
      side = BorderSide(color: cs.outline);
    } else {
      fill = cs.onSurface.withValues(alpha: dark ? 0.16 : 0.08);
      // 0.78 of onSurface on this fill stays well above 4.5:1 in both modes.
      labelColor = cs.onSurface.withValues(alpha: 0.78);
      side = BorderSide(color: cs.onSurface.withValues(alpha: 0.35));
    }
    // Not a framework-disabled chip (onSelected null): Flutter fades those
    // to ~38% opacity whatever colours we set, which is the 2:1 contrast
    // problem. The chip stays "enabled" for painting; taps are ignored and
    // the semantics say disabled.
    return LayoutBuilder(
      builder: (context, box) {
        // 32 = chip padding (28) + slack; granted/busy chips also carry the
        // check or spinner slot (+28). Give the label a hard
        // width so a long name wraps and the chip grows with it (the chip's own
        // sizing left a 2-line label overflowing a one-line chip).
        final maxLabel = box.maxWidth.isFinite
            ? (box.maxWidth - (isGranted || isBusy ? 60 : 32)).clamp(
                40.0,
                double.infinity,
              )
            : double.infinity;
        return _buildChip(
          context,
          cs: cs,
          fill: fill,
          labelColor: labelColor,
          onFill: onFill,
          side: side,
          maxLabel: maxLabel,
        );
      },
    );
  }

  Widget _buildChip(
    BuildContext context, {
    required ColorScheme cs,
    required Color fill,
    required Color labelColor,
    required Color onFill,
    required BorderSide side,
    required double maxLabel,
  }) {
    // The chip itself stays "enabled" for painting, so its own semantics would
    // still advertise a tap action to screen readers. Replace them: one node
    // with the label, selected state, and a tap action only when enabled.
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: label,
      button: true,
      enabled: enabled,
      selected: isGranted,
      onTap: enabled && onToggle != null ? onToggle : null,
      child: IgnorePointer(
        ignoring: !enabled,
        child: FilterChip(
          // The chip's default label is one line with a fade; permission names
          // are long ("Admin Management"), so wrap instead of cutting.
          label: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxLabel),
            child: Text(
              label,
              softWrap: true,
              maxLines: 3,
              textWidthBasis: TextWidthBasis.longestLine,
              overflow: TextOverflow.visible,
              style: TextStyle(fontSize: 12, color: labelColor),
            ),
          ),
          selected: isGranted,
          showCheckmark: true,
          checkmarkColor: onFill,
          color: WidgetStatePropertyAll(fill),
          side: side,
          avatar: isBusy
              ? SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: isGranted ? onFill : null,
                  ),
                )
              : null,
          onSelected: (_) {
            if (enabled) onToggle?.call();
          },
        ),
      ),
    );
  }
}

/// Deepens [c] until white text reaches 4.5:1 on it. The same chip is used in
/// light and dark mode, so the fill is derived, never hard-coded.
@visibleForTesting
Color memberChipGrantedFill(Color c) {
  double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  var out = c;
  for (var i = 0; i < 20 && contrast(Colors.white, out) < 4.5; i++) {
    out = Color.lerp(out, Colors.black, 0.08)!;
  }
  return out;
}
