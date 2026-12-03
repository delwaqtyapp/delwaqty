import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';

/// True only when `platform_settings.feature_flags.multi_role_enabled` is
/// true. Ships dark: while the flag is false this section renders nothing.
final multiRoleEnabledProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    final res = await Supabase.instance.client
        .from('platform_settings')
        .select('feature_flags')
        .limit(1)
        .maybeSingle();
    final flags = res?['feature_flags'];
    return flags is Map && flags['multi_role_enabled'] == true;
  } catch (_) {
    return false;
  }
});

/// Extra app roles held by one member (`user_roles`, owner-readable).
final memberExtraRolesProvider = FutureProvider.autoDispose
    .family<List<String>, String>((ref, memberId) async {
      final rows = await Supabase.instance.client
          .from('user_roles')
          .select('role')
          .eq('user_id', memberId);
      return [for (final r in rows as List) (r as Map)['role'] as String];
    });

/// Owner-only card to add or remove EXTRA app roles for a member through
/// owner_grant_user_role / owner_revoke_user_role (554). UI only: the server
/// re-checks owner, the feature flag and the primary-role allowlist.
class ExtraRolesSection extends ConsumerStatefulWidget {
  const ExtraRolesSection({
    super.key,
    required this.memberId,
    required this.primaryRole,
  });

  final String memberId;
  final String primaryRole;

  static const _assignable = ['merchant', 'driver', 'delivery', 'provider'];
  static const _primaryAllowed = {
    'customer',
    'merchant',
    'driver',
    'provider',
    'delivery',
  };

  @override
  ConsumerState<ExtraRolesSection> createState() => _ExtraRolesSectionState();
}

class _ExtraRolesSectionState extends ConsumerState<ExtraRolesSection> {
  bool _busy = false;

  String _label(AppLocalizations l10n, String role) => switch (role) {
    'merchant' => l10n.extraRoleMerchant,
    'driver' => l10n.extraRoleDriver,
    'delivery' => l10n.extraRoleDelivery,
    'provider' => l10n.extraRoleProvider,
    _ => role,
  };

  Future<void> _run(String fn, String role) async {
    final l10n = AppLocalizations.of(context);
    final revoke = fn == 'owner_revoke_user_role';
    if (revoke) {
      final ok = await ConfirmDialog.show(
        context,
        title: l10n.extraRoleRemoveTitle,
        message: l10n.extraRoleRemoveBody,
        confirmLabel: l10n.extraRoleRemoveConfirm,
        isDestructive: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.rpc(
        fn,
        params: {'p_user': widget.memberId, 'p_role': role},
      );
      ref.invalidate(memberExtraRolesProvider(widget.memberId));
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(revoke ? l10n.extraRoleRemoved : l10n.extraRoleAdded),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(appErrorText(context, e)),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    final enabled = ref.watch(multiRoleEnabledProvider).value ?? false;
    if (!isOwner ||
        !enabled ||
        !ExtraRolesSection._primaryAllowed.contains(widget.primaryRole)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final held = ref.watch(memberExtraRolesProvider(widget.memberId)).value;
    if (held == null) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.extraRolesTitle,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final role in ExtraRolesSection._assignable)
                  if (role != widget.primaryRole)
                    held.contains(role)
                        ? InputChip(
                            label: Text(_label(l10n, role)),
                            onDeleted: _busy
                                ? null
                                : () => _run('owner_revoke_user_role', role),
                          )
                        : ActionChip(
                            avatar: const Icon(Icons.add, size: 16),
                            label: Text(_label(l10n, role)),
                            onPressed: _busy
                                ? null
                                : () => _run('owner_grant_user_role', role),
                          ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
