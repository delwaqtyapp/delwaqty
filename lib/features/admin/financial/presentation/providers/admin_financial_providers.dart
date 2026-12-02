import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/features/admin/financial/data/datasources/remote/supabase_admin_financial_data_source.dart';
import 'package:delwaqty/features/admin/financial/data/repositories/admin_financial_repository_impl.dart';
import 'package:delwaqty/features/admin/financial/domain/entities/admin_financial_entities.dart';
import 'package:delwaqty/features/admin/financial/domain/repositories/admin_financial_repository.dart';

final adminFinancialDataSourceProvider = Provider<AdminFinancialDataSource>((
  ref,
) {
  return AdminFinancialDataSource(ref.watch(supabaseClientProvider));
});

final adminFinancialRepositoryProvider = Provider<AdminFinancialRepository>((
  ref,
) {
  return AdminFinancialRepositoryImpl(
    ref.watch(adminFinancialDataSourceProvider),
  );
});

final adminTopupStatusFilterProvider = StateProvider<String?>((ref) => null);

final adminCommissionTopupStatusFilterProvider = StateProvider<String?>(
  (ref) => 'pending',
);

final adminCommissionTopupsProvider =
    FutureProvider<List<AdminCommissionTopup>>((ref) {
      return ref
          .watch(adminFinancialRepositoryProvider)
          .listCommissionTopups(
            ref.watch(adminCommissionTopupStatusFilterProvider),
          );
    });

final adminTopupRequestsProvider = FutureProvider<List<AdminTopupRequest>>((
  ref,
) {
  final repo = ref.watch(adminFinancialRepositoryProvider);
  return repo.listTopupRequests(ref.watch(adminTopupStatusFilterProvider));
});

final adminCollectionSummaryProvider = FutureProvider<CollectionSummary>((ref) {
  return ref.watch(adminFinancialRepositoryProvider).collectionSummary();
});

final adminCollectionsProvider = FutureProvider<List<CollectionRecord>>((ref) {
  return ref.watch(adminFinancialRepositoryProvider).listCollections();
});

final adminSettlementsProvider = FutureProvider<List<SettlementRecord>>((ref) {
  return ref.watch(adminFinancialRepositoryProvider).listSettlements();
});

final adminReceivingAccountsProvider = FutureProvider<List<ReceivingAccount>>((
  ref,
) {
  return ref
      .watch(adminFinancialRepositoryProvider)
      .listPlatformReceivingAccounts();
});

final adminReceivingWalletsProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) {
      return ref
          .watch(adminFinancialRepositoryProvider)
          .listAdminReceivingWallets();
    });

/// L3: true when the latest [adminIsOwnerProvider] read failed. The
/// provider still fails closed to false, but callers can now tell
/// "checked, not the owner" apart from "could not check" and warn.
/// Owner-only permissions stay hidden from the grant/revoke lists
/// until the check succeeds, by design (server enforcement stands).
final adminOwnerCheckFailedProvider = StateProvider<bool>((ref) => false);

final adminIsOwnerProvider = FutureProvider<bool>((ref) async {
  final uid = Supabase.instance.client.auth.currentUser?.id;
  if (uid == null) return false;
  ref.read(adminOwnerCheckFailedProvider.notifier).state = false;
  try {
    final res = await Supabase.instance.client
        .from('users')
        .select('role')
        .eq('id', uid)
        .maybeSingle();
    return (res?['role'] as String?) == 'owner';
  } catch (_) {
    ref.read(adminOwnerCheckFailedProvider.notifier).state = true;
    return false;
  }
});

final graceTargetProvider = StateProvider<String>((ref) => '');

final graceAccountProvider = FutureProvider<GraceAccount?>((ref) {
  final target = ref.watch(graceTargetProvider).trim();
  if (target.isEmpty) return Future.value();
  return ref.watch(adminFinancialRepositoryProvider).getGrace(target);
});

final platformCollectionAuditProvider = FutureProvider<Map<String, dynamic>>((
  ref,
) {
  return ref.watch(adminFinancialRepositoryProvider).platformCollectionAudit();
});

final platformSettlementAuditProvider = FutureProvider<Map<String, dynamic>>((
  ref,
) {
  return ref.watch(adminFinancialRepositoryProvider).platformSettlementAudit();
});
