import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:delwaqty/features/admin/data/datasources/remote/platform_intelligence_data_source.dart';
import 'package:delwaqty/features/admin/domain/entities/platform_intelligence.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';

// ─── Data Source Provider ─────────────────────────────────

final platformIntelligenceDataSourceProvider =
    Provider<PlatformIntelligenceDataSource>((ref) {
      return PlatformIntelligenceDataSource();
    });

// ─── Admin Scope State ────────────────────────────────────

final adminScopeRegionProvider = StateProvider<String?>((ref) => null);

// ─── Admin Region Scope (373) ─────────────────────────────

/// The signed-in admin's geographic footprint, from the
/// admin_my_scope_region_ids RPC. Owner/country admins are unrestricted;
/// region-scoped admins get their assigned roots and every covered region id;
/// anyone else is restricted with empty sets. Used to gate the Command Center
/// region selector and the /admin/regions controls.
class AdminRegionScope {
  const AdminRegionScope({
    required this.unrestricted,
    required this.rootIds,
    required this.regionIds,
  });

  final bool unrestricted;
  final List<String> rootIds;
  final Set<String> regionIds;

  static const restricted = AdminRegionScope(
    unrestricted: false,
    rootIds: <String>[],
    regionIds: <String>{},
  );

  bool covers(String regionId) => unrestricted || regionIds.contains(regionId);
}

final adminRegionScopeProvider = FutureProvider<AdminRegionScope>((ref) async {
  try {
    final res = await ref
        .watch(supabaseClientProvider)
        .rpc('admin_my_scope_region_ids');
    if (res is! Map) return AdminRegionScope.restricted;
    final unrestricted = res['unrestricted'] == true;
    List<String> idsOf(String key) => res[key] is List
        ? (res[key] as List).map((e) => e.toString()).toList()
        : const <String>[];
    return AdminRegionScope(
      unrestricted: unrestricted,
      rootIds: idsOf('root_ids'),
      regionIds: idsOf('region_ids').toSet(),
    );
  } catch (_) {
    // Fail closed: a scope we cannot load must not unlock governorate-wide
    // controls for a scoped admin.
    return AdminRegionScope.restricted;
  }
});

/// Region entities for the scoped admin's assigned roots, for pickers that
/// must start at the admin's own regions instead of all governorates.
final adminScopeRootsProvider = FutureProvider<List<Region>>((ref) async {
  final scope = await ref.watch(adminRegionScopeProvider.future);
  if (scope.unrestricted || scope.rootIds.isEmpty) return const <Region>[];
  final repo = ref.watch(regionRepositoryProvider);
  final roots = <Region>[];
  for (final id in scope.rootIds) {
    final region = await repo
        .getRegion(id)
        .then<Region?>((r) => r, onError: (Object _) => null);
    if (region != null) roots.add(region);
  }
  return roots;
});

// ─── Time Filter State ────────────────────────────────────

enum AdminTimePeriod { today, week, month, quarter, all }

class AdminTimeFilter {
  const AdminTimeFilter({
    this.period = AdminTimePeriod.all,
    this.from,
    this.to,
  });

  final AdminTimePeriod period;
  final DateTime? from;
  final DateTime? to;

  AdminTimeFilter copyWith({
    AdminTimePeriod? period,
    DateTime? from,
    DateTime? to,
  }) {
    return AdminTimeFilter(
      period: period ?? this.period,
      from: from ?? this.from,
      to: to ?? this.to,
    );
  }

  (DateTime?, DateTime?) get dateRange {
    final now = DateTime.now();
    return switch (period) {
      AdminTimePeriod.today => (DateTime(now.year, now.month, now.day), now),
      AdminTimePeriod.week => (now.subtract(const Duration(days: 7)), now),
      AdminTimePeriod.month => (DateTime(now.year, now.month), now),
      AdminTimePeriod.quarter => (
        DateTime(
          now.month <= 3 ? now.year - 1 : now.year,
          now.month <= 3 ? 10 + now.month : now.month - 2,
        ),
        now,
      ),
      AdminTimePeriod.all => (null, null),
    };
  }
}

final adminTimeFilterProvider = StateProvider<AdminTimeFilter>(
  (ref) => const AdminTimeFilter(),
);

// ─── KPI Summary ──────────────────────────────────────────

final platformKpiProvider = FutureProvider<PlatformKpiSummary>((ref) async {
  final ds = ref.watch(platformIntelligenceDataSourceProvider);
  final filter = ref.watch(adminTimeFilterProvider);
  final regionId = ref.watch(adminScopeRegionProvider);
  final (from, to) = filter.dateRange;
  return ds.getKpiSummary(from: from, to: to, regionId: regionId);
});

// ─── Service Performance ──────────────────────────────────

final servicePerformanceProvider = FutureProvider<ServicePerformance>((
  ref,
) async {
  final ds = ref.watch(platformIntelligenceDataSourceProvider);
  final filter = ref.watch(adminTimeFilterProvider);
  final (from, to) = filter.dateRange;
  return ds.getServicePerformance(from: from, to: to);
});

// ─── Delivery Intelligence ────────────────────────────────

final deliveryIntelligenceProvider = FutureProvider<DeliveryIntelligence>((
  ref,
) async {
  final ds = ref.watch(platformIntelligenceDataSourceProvider);
  final filter = ref.watch(adminTimeFilterProvider);
  final (from, to) = filter.dateRange;
  return ds.getDeliveryIntelligence(from: from, to: to);
});

// ─── Merchant Intelligence ────────────────────────────────

final merchantIntelligenceProvider = FutureProvider<MerchantIntelligence>((
  ref,
) async {
  final ds = ref.watch(platformIntelligenceDataSourceProvider);
  final filter = ref.watch(adminTimeFilterProvider);
  final (from, to) = filter.dateRange;
  return ds.getMerchantIntelligence(from: from, to: to);
});

// ─── Wallet Intelligence ──────────────────────────────────

final walletIntelligenceProvider = FutureProvider<WalletIntelligence>((
  ref,
) async {
  final ds = ref.watch(platformIntelligenceDataSourceProvider);
  final filter = ref.watch(adminTimeFilterProvider);
  final (from, to) = filter.dateRange;
  return ds.getWalletIntelligence(from: from, to: to);
});

// ─── Provider Intelligence ────────────────────────────────

final providerIntelligenceProvider = FutureProvider<ProviderIntelligence>((
  ref,
) async {
  final ds = ref.watch(platformIntelligenceDataSourceProvider);
  final filter = ref.watch(adminTimeFilterProvider);
  final (from, to) = filter.dateRange;
  return ds.getProviderIntelligence(from: from, to: to);
});

// ─── Commission Summary ───────────────────────────────────

final commissionSummaryProvider = FutureProvider<CommissionSummary>((
  ref,
) async {
  final ds = ref.watch(platformIntelligenceDataSourceProvider);
  final filter = ref.watch(adminTimeFilterProvider);
  final (from, to) = filter.dateRange;
  return ds.getCommissionSummary(from: from, to: to);
});

// ─── Complaint Summary ────────────────────────────────────

final complaintSummaryProvider = FutureProvider<ComplaintSummary>((ref) async {
  final ds = ref.watch(platformIntelligenceDataSourceProvider);
  final filter = ref.watch(adminTimeFilterProvider);
  final (from, to) = filter.dateRange;
  return ds.getComplaintSummary(from: from, to: to);
});

// ─── Transaction Ledger ───────────────────────────────────

final transactionLedgerProvider =
    FutureProvider.family<
      TransactionLedger,
      ({String? type, String? search, int page})
    >((ref, params) async {
      final ds = ref.watch(platformIntelligenceDataSourceProvider);
      final filter = ref.watch(adminTimeFilterProvider);
      final (from, to) = filter.dateRange;
      return ds.getTransactionLedger(
        from: from,
        to: to,
        type: params.type,
        search: params.search,
        offset: params.page * 50,
      );
    });

// ─── Revenue Overview ─────────────────────────────────────

final revenueOverviewProvider = FutureProvider.family<RevenueOverview, String?>(
  (ref, period) async {
    final ds = ref.watch(platformIntelligenceDataSourceProvider);
    final filter = ref.watch(adminTimeFilterProvider);
    final (from, to) = filter.dateRange;
    return ds.getRevenueOverview(period: period, from: from, to: to);
  },
);

// ─── Orders Timeseries ────────────────────────────────────

final ordersTimeseriesProvider = FutureProvider<TimeseriesData>((ref) async {
  final ds = ref.watch(platformIntelligenceDataSourceProvider);
  final filter = ref.watch(adminTimeFilterProvider);
  final (from, to) = filter.dateRange;
  return ds.getOrdersTimeseries(from: from, to: to);
});

// ─── Operational Alerts ───────────────────────────────────

final operationalAlertsProvider = FutureProvider<List<OperationalAlert>>((
  ref,
) async {
  final ds = ref.watch(platformIntelligenceDataSourceProvider);
  return ds.getOperationalAlerts();
});

// ─── Revenue Breakdown ────────────────────────────────────

final revenueBreakdownProvider = FutureProvider<RevenueOverview>((ref) async {
  final ds = ref.watch(platformIntelligenceDataSourceProvider);
  final filter = ref.watch(adminTimeFilterProvider);
  // The scope selector drives every region-aware dashboard RPC. The RPC
  // validates the region against the caller's footprint and returns nothing
  // for one outside it, so a stale selection cannot widen the numbers.
  final regionId = ref.watch(adminScopeRegionProvider);
  final (from, to) = filter.dateRange;
  return ds.getRevenueBreakdown(from: from, to: to, regionId: regionId);
});
