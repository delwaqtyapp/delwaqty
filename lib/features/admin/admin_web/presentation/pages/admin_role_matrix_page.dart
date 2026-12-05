import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/auth/admin_permission_catalog.dart';
import 'package:delwaqty/core/auth/admin_permission_labels.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_glass_header.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';

/// What the server says about permissions (get_permission_matrix, 651):
/// every valid code, the default set, and the owner-only codes. The client
/// keeps no copy of these lists.
final permissionMatrixProvider =
    FutureProvider.autoDispose<Map<String, Set<String>>>((ref) async {
      final res = await Supabase.instance.client.rpc('get_permission_matrix');
      final map = Map<String, dynamic>.from(res as Map);
      Set<String> set(String k) =>
          (map[k] as List? ?? const []).map((e) => e.toString()).toSet();
      return {
        'all': set('all'),
        'defaults': set('defaults'),
        'owner_only': set('owner_only'),
      };
    });

/// Read-only matrix: every permission, who holds it by default, and who may
/// hand it out. Pure display; the server enforces everything.
///
/// Visual redesign (P3): glass cards per permission group, granted /
/// not-granted states as chips, owner-only codes shown locked. The hierarchy
/// rules of SPEC §4 are reflected here as locked states, not as new
/// permissions: a delegate never sees a grantable chip for a code the owner
/// did not give him, and owner-only codes stay locked for everyone but the
/// owner. No permission code, migration or enforcement logic changes here.
class AdminRoleMatrixPage extends ConsumerWidget {
  const AdminRoleMatrixPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final async = ref.watch(permissionMatrixProvider);
    final padding = MediaQuery.sizeOf(context).width < 600 ? 16.0 : 32.0;

    return Padding(
      padding: EdgeInsets.all(padding),
      child: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.rolesMatrixLoadFailed, style: AppTextStyles.bodyMedium),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => ref.invalidate(permissionMatrixProvider),
                child: Text(l10n.retry),
              ),
            ],
          ),
        ),
        data: (m) {
          final known = m['all']!;
          final defaults = m['defaults']!;
          final ownerOnly = m['owner_only']!;
          return ListView(
            children: [
              AdminGlassHeader(
                title: l10n.rolesMatrixTitle,
                subtitle: l10n.rolesMatrixIntro,
                icon: Icons.rule_rounded,
              ),
              const SizedBox(height: 16),
              for (final entry in kAdminPermissionGroups.entries) ...[
                _GroupCard(
                  title: adminPermissionGroupLabel(l10n, entry.key),
                  codes: entry.value.where(known.contains).toList(),
                  defaults: defaults,
                  ownerOnly: ownerOnly,
                  l10n: l10n,
                ),
                const SizedBox(height: 12),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.title,
    required this.codes,
    required this.defaults,
    required this.ownerOnly,
    required this.l10n,
  });

  final String title;
  final List<String> codes;
  final Set<String> defaults;
  final Set<String> ownerOnly;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    if (codes.isEmpty) return const SizedBox.shrink();
    final grantedCount = codes.where(defaults.contains).length;
    return GlassCard(
      padding: const EdgeInsets.all(AppSpacing.d16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: AppTextStyles.titleSmall.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              AdminStatusChip(
                label: '$grantedCount / ${codes.length}',
                color: AppColors.brandPurple,
                icon: Icons.check_rounded,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.d8),
          const Divider(height: 1),
          for (final code in codes) ...[
            _PermissionRow(
              code: code,
              isDefault: defaults.contains(code),
              isOwnerOnly: ownerOnly.contains(code),
              l10n: l10n,
            ),
          ],
        ],
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.code,
    required this.isDefault,
    required this.isOwnerOnly,
    required this.l10n,
  });

  final String code;
  final bool isDefault;
  final bool isOwnerOnly;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.d8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              adminPermissionLabel(l10n, code),
              style: AppTextStyles.bodyMedium.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.d8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              AdminStatusChip(
                label: '${l10n.rolesMatrixColOwner}: ${l10n.rolesMatrixYes}',
                color: AppColors.successLight,
                icon: Icons.check_rounded,
              ),
              AdminStatusChip(
                label:
                    '${l10n.rolesMatrixColAdmin}: ${isDefault ? l10n.rolesMatrixYes : l10n.rolesMatrixIfGranted}',
                color: isDefault ? AppColors.successLight : AppColors.textMuted,
                icon: isDefault ? Icons.check_rounded : Icons.schedule_rounded,
              ),
              AdminStatusChip(
                label:
                    '${l10n.rolesMatrixColGrant}: ${isOwnerOnly ? l10n.rolesMatrixOwnerOnly : l10n.rolesMatrixOwnerOrSupervisor}',
                color: isOwnerOnly
                    ? AppColors.errorLight
                    : AppColors.brandPurple,
                icon: isOwnerOnly
                    ? Icons.lock_rounded
                    : Icons.supervisor_account_rounded,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
