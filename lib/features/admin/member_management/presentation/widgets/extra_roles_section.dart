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

  String _label(String role, bool ar) => switch (role) {
    'merchant' => ar ? 'تاجر' : 'Merchant',
    'driver' => ar ? 'سائق' : 'Driver',
    'delivery' => ar ? 'كابتن توصيل' : 'Delivery captain',
    'provider' => ar ? 'مقدم خدمة' : 'Service provider',
    _ => role,
  };

  Future<void> _run(String fn, String role) async {
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.rpc(
        fn,
        params: {'p_user': widget.memberId, 'p_role': role},
      );
      ref.invalidate(memberExtraRolesProvider(widget.memberId));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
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
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final held = ref.watch(memberExtraRolesProvider(widget.memberId)).value;
    if (held == null) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ar ? 'أدوار إضافية للحساب' : 'Extra app roles',
              style: const TextStyle(fontWeight: FontWeight.w700),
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
                            label: Text(_label(role, ar)),
                            onDeleted: _busy
                                ? null
                                : () => _run('owner_revoke_user_role', role),
                          )
                        : ActionChip(
                            avatar: const Icon(Icons.add, size: 16),
                            label: Text(_label(role, ar)),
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
