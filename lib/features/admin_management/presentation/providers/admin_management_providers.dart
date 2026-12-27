import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/entities/admin_account.dart';
import '../../domain/repositories/admin_management_repository.dart';
import '../../data/datasources/remote/admin_management_data_source.dart';
import '../../data/repositories/admin_management_repository_impl.dart';

final adminManagementDataSourceProvider = Provider<AdminManagementDataSource>(
  (ref) => AdminManagementDataSource(),
);

final adminManagementRepositoryProvider = Provider<AdminManagementRepository>((
  ref,
) {
  return AdminManagementRepositoryImpl(
    ref.watch(adminManagementDataSourceProvider),
  );
});

/// All admins (extended identity contract). Refresh to pick up changes.
final adminsListProvider = FutureProvider<List<AdminAccount>>((ref) async {
  return ref.watch(adminManagementRepositoryProvider).fetchAdmins();
});

/// L5: server-searched admins. An empty query is the full list, so the
/// list page watches this one provider and debounces the query itself.
final adminsSearchProvider = FutureProvider.family<List<AdminAccount>, String>((
  ref,
  query,
) async {
  return ref
      .watch(adminManagementRepositoryProvider)
      .fetchAdmins(search: query.isEmpty ? null : query);
});

/// F24: the current user's effective permission codes, via the existing
/// get_admin_permissions RPC (self-read is allowed). Note the owner is
/// NOT in this set for FINANCIAL_VIEW / SETTINGS_VIEW -- the RPC's
/// owner set (v_all) doesn't list them -- so gates must OR in
/// adminIsOwnerProvider separately. The server still enforces every
/// mutation; this is navigation only.
final myAdminPermissionsProvider = FutureProvider<Set<String>>((ref) async {
  final uid = Supabase.instance.client.auth.currentUser?.id;
  if (uid == null) return const {};
  final perms = await ref.watch(adminPermissionsProvider(uid).future);
  final effective = (perms['effective'] as List? ?? const []).map(
    (e) => e.toString(),
  );
  return effective.toSet();
});

/// 1433: the caller's own authority, as the server defines it - owner, or a
/// country admin (a descendants assignment on a top-level region). The web
/// shell gates its Admin Management section on this rather than on the retired
/// ADMIN_* codes, which every admin used to hold and no guard ever read.
/// 1433: read the caller's authority from the function that reports it.
///
/// Not from get_admin_permissions: that payload emits authorized, grants,
/// effective and denied, and nothing else, so reading is_owner off it returned
/// null, the nav treated null as "show everything", and the gate passed for
/// every admin while carrying a comment that said it was gated.
///
/// A missing field is a REFUSAL, not a permission: anything other than a map
/// with a literal true is false. The only state that shows everything is the
/// provider not having resolved yet, which is the nav's loading branch.
final myAdminAuthorityProvider =
    FutureProvider<({bool isOwner, bool isCountryAdmin})>((ref) async {
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid == null) return (isOwner: false, isCountryAdmin: false);
      final res = await Supabase.instance.client.rpc('admin_caller_authority');
      return adminAuthorityFrom(res);
    });

/// The mapping above, on its own so it can be tested without a network: an
/// absent key, a null payload or a non-map all mean "no authority", never
/// "unknown, so allow".
({bool isOwner, bool isCountryAdmin}) adminAuthorityFrom(Object? payload) {
  if (payload is! Map) return (isOwner: false, isCountryAdmin: false);
  return (
    isOwner: payload['is_owner'] == true,
    isCountryAdmin: payload['is_country_admin'] == true,
  );
}

/// Single admin resolved from the list by id.
final adminDetailProvider = FutureProvider.family<AdminAccount?, String>((
  ref,
  id,
) async {
  final list = await ref.watch(adminsListProvider.future);
  return list.where((a) => a.id == id).firstOrNull;
});

final adminPermissionsProvider =
    FutureProvider.family<Map<String, dynamic>, String>((ref, id) async {
      return ref.watch(adminManagementRepositoryProvider).fetchPermissions(id);
    }, retry: (_, _) => null);

final adminAuditProvider = FutureProvider.family<List<AdminAuditEntry>, String>(
  (ref, id) async {
    return ref.watch(adminManagementRepositoryProvider).fetchAuditHistory(id);
  },
);

/// Performs sensitive admin actions and invalidates affected state.
final adminActionProvider = AsyncNotifierProvider<AdminActionNotifier, void>(
  AdminActionNotifier.new,
);

class AdminActionNotifier extends AsyncNotifier<void> {
  @override
  Future<void> build() async {}

  Future<void> _run(String id, Future<void> Function() action) async {
    state = const AsyncLoading();
    try {
      await action();
      ref.invalidate(adminsListProvider);
      ref.invalidate(adminDetailProvider(id));
      ref.invalidate(adminPermissionsProvider(id));
      ref.invalidate(adminAuditProvider(id));
      state = const AsyncData(null);
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<void> assignRole({
    required String id,
    required String adminId,
    required String role,
    String? reason,
  }) => _run(
    id,
    () => ref
        .read(adminManagementRepositoryProvider)
        .assignRole(adminId: adminId, role: role, reason: reason),
  );

  Future<void> assignRegion({
    required String id,
    required String adminId,
    required String regionId,
    String scope = 'descendants',
  }) => _run(
    id,
    () => ref
        .read(adminManagementRepositoryProvider)
        .assignRegion(adminId: adminId, regionId: regionId, scope: scope),
  );

  Future<void> changeSupervisor({
    required String id,
    required String adminId,
    required String newSupervisorId,
    String? reason,
  }) => _run(
    id,
    () => ref
        .read(adminManagementRepositoryProvider)
        .changeSupervisor(
          adminId: adminId,
          newSupervisorId: newSupervisorId,
          reason: reason,
        ),
  );

  Future<void> deactivate({
    required String id,
    required String adminId,
    String? reason,
  }) => _run(
    id,
    () => ref
        .read(adminManagementRepositoryProvider)
        .deactivate(adminId: adminId, reason: reason),
  );

  Future<void> reactivate({
    required String id,
    required String adminId,
    String? reason,
  }) => _run(
    id,
    () => ref
        .read(adminManagementRepositoryProvider)
        .reactivate(adminId: adminId, reason: reason),
  );

  Future<void> grantPermission({
    required String id,
    required String adminId,
    required String permission,
    String? regionId,
  }) => _run(
    id,
    () => ref
        .read(adminManagementRepositoryProvider)
        .grantPermission(
          adminId: adminId,
          permission: permission,
          regionId: regionId,
        ),
  );

  Future<void> revokePermission({
    required String id,
    required String adminId,
    required String permission,
    String? regionId,
  }) => _run(
    id,
    () => ref
        .read(adminManagementRepositoryProvider)
        .revokePermission(
          adminId: adminId,
          permission: permission,
          regionId: regionId,
        ),
  );
}
