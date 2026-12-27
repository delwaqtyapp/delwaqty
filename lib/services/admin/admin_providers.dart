import 'dart:async';

import 'package:delwaqty/features/admin/domain/admin_rpc_rows.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/admin/domain/entities/admin_models.dart';
import 'package:delwaqty/data/repositories/admin_repository.dart';
import 'package:delwaqty/services/admin/admin_service.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ─── Repository & Service Providers ────────────────────────

final adminRepositoryProvider = Provider<AdminRepository>((ref) {
  return AdminRepository();
});

final adminServiceProvider = Provider<AdminService>((ref) {
  return AdminService(ref.watch(adminRepositoryProvider));
});

// ─── Dashboard Metrics ─────────────────────────────────────

final dashboardMetricsProvider = FutureProvider<AdminDashboardMetrics>((
  ref,
) async {
  final adminService = ref.watch(adminServiceProvider);
  return adminService.getDashboardMetrics();
});

// ─── Recent Activity ───────────────────────────────────────

/// Query parameters for the admin audit log (server-side search +
/// pagination, F38). [limit] is the page size; [offset] grows by [limit]
/// on every load-more.
class AdminAuditQuery {
  const AdminAuditQuery({this.search, this.limit = 20, this.offset = 0});

  final String? search;
  final int limit;
  final int offset;

  @override
  bool operator ==(Object other) =>
      other is AdminAuditQuery &&
      other.search == search &&
      other.limit == limit &&
      other.offset == offset;

  @override
  int get hashCode => Object.hash(search, limit, offset);
}

final recentActivityProvider =
    FutureProvider.family<List<AdminActivityLog>, AdminAuditQuery>((
      ref,
      query,
    ) async {
      final adminService = ref.watch(adminServiceProvider);
      return adminService.getRecentActivity(
        limit: query.limit,
        offset: query.offset,
        search: query.search,
      );
    });

// ─── Admin Users ───────────────────────────────────────────

final adminUsersProvider = FutureProvider<List<AdminUser>>((ref) async {
  final adminService = ref.watch(adminServiceProvider);
  return adminService.getUsers();
});

// ─── Merchants ─────────────────────────────────────────────

final adminMerchantsProvider =
    FutureProvider.family<List<Map<String, dynamic>>, AdminMerchantsQuery>((
      ref,
      query,
    ) async {
      final adminService = ref.watch(adminServiceProvider);
      return adminService.getMerchants(
        search: query.search,
        status: query.status,
      );
    });

/// Pending merchants for the More tile badge. autoDispose, so every visit to
/// the More page reads fresh; the merchants page also invalidates it after a
/// status change or delete (adminMerchantsProvider is kept alive, so it would
/// go stale).
final adminPendingMerchantsCountProvider = FutureProvider.autoDispose<int>((
  ref,
) async {
  final merchants = await ref
      .watch(adminServiceProvider)
      .getMerchants(status: 'pending');
  return merchants.length;
});

/// Query parameters for the admin merchants list.
class AdminMerchantsQuery {
  const AdminMerchantsQuery({this.search, this.status});

  final String? search;
  final String? status;

  @override
  bool operator ==(Object other) =>
      other is AdminMerchantsQuery &&
      other.search == search &&
      other.status == status;

  @override
  int get hashCode => Object.hash(search, status);
}

final adminMerchantsSearchProvider =
    NotifierProvider<AdminMerchantsSearchNotifier, String>(
      AdminMerchantsSearchNotifier.new,
    );

class AdminMerchantsSearchNotifier extends Notifier<String> {
  Timer? _debounce;

  @override
  String build() => '';

  void update(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      state = value;
    });
  }
}

// ─── Content Moderation ───────────────────────────────────

final adminMerchantReviewsProvider = FutureProvider<List<Map<String, dynamic>>>(
  (ref) async {
    final adminService = ref.watch(adminServiceProvider);
    return adminService.getRecentMerchantReviews();
  },
);

final adminServiceReviewsProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final adminService = ref.watch(adminServiceProvider);
  return adminService.getRecentServiceReviews();
});

// ─── Orders ────────────────────────────────────────────────

final adminOrdersProvider =
    FutureProvider.family<List<Map<String, dynamic>>, AdminOrdersQuery>((
      ref,
      query,
    ) async {
      final adminService = ref.watch(adminServiceProvider);
      return adminService.getOrders(
        search: query.search,
        status: query.status,
        limit: query.limit,
      );
    });

/// Query parameters for the admin orders list (search + status filter +
/// page size). [limit] grows on load-more; the repository ranges
/// [0, limit) server-side, so the list no longer silently truncates at 50.
class AdminOrdersQuery {
  const AdminOrdersQuery({this.search, this.status, this.limit = 50});

  final String? search;
  final String? status;
  final int limit;

  @override
  bool operator ==(Object other) =>
      other is AdminOrdersQuery &&
      other.search == search &&
      other.status == status &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(search, status, limit);
}

/// Debounces the free-text search so every keystroke does not fire an RPC.
final adminOrdersSearchProvider =
    NotifierProvider<AdminOrdersSearchNotifier, String>(
      AdminOrdersSearchNotifier.new,
    );

class AdminOrdersSearchNotifier extends Notifier<String> {
  Timer? _debounce;

  @override
  String build() => '';

  void update(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      state = value;
    });
  }
}

// ─── Platform Settings ─────────────────────────────────────

final platformSettingsProvider = FutureProvider<Map<String, dynamic>>((
  ref,
) async {
  final adminService = ref.watch(adminServiceProvider);
  return adminService.getSettings();
});

// ─── Commission Rules (052) ────────────────────────────────

final commissionRulesProvider = FutureProvider<Map<String, dynamic>>((
  ref,
) async {
  final client = ref.watch(supabaseClientProvider);
  final response = await client.rpc('list_commission_rules');
  return Map<String, dynamic>.from(response as Map);
});

// ─── Provider Pricing (397) ──────────────────────────────────

/// Signed-in user id, streamed so dependents rebuild on account switch.
/// The pricing providers below watch it: a switch refetches under the new
/// account instead of showing the previous account's data.
final adminAuthUidProvider = StreamProvider.autoDispose<String?>((ref) {
  return Supabase.instance.client.auth.onAuthStateChange.map(
    (event) => event.session?.user.id,
  );
});

Map<String, dynamic> parseCategoryPricingResponse(Object? response) {
  const operation = 'admin_list_category_pricing';
  final data = parseAdminRpcObject(response, operation: operation);
  final items = parseAdminRpcRows(data['items'], operation: '$operation.items');
  if (data['ok'] == false ||
      data['can_edit'] is! bool ||
      data['platform_default_hourly_rate'] is! num) {
    throw const FormatException(
      'admin_list_category_pricing returned an incomplete response.',
    );
  }
  return {...data, 'items': items};
}

final categoryPricingProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
      ref.watch(adminAuthUidProvider);
      final client = ref.watch(supabaseClientProvider);
      final response = await client.rpc('admin_list_category_pricing');
      return parseCategoryPricingResponse(response);
    }, retry: (_, _) => null);

// The paginated provider-pricing list is fetched imperatively by
// AdminProviderPricingPage (fixed page size, increasing offset) and
// cleared/refetched on account switch via adminAuthUidProvider.

// ─── Pending Approval Requests (052) ───────────────────────

final pendingApprovalsProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final client = ref.watch(supabaseClientProvider);
  final response = await client.rpc('list_approval_requests');
  if (response == null) {
    return [];
  }
  final data = (response as Map)['requests'] as List;
  return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
});

// ─── Active Drivers ────────────────────────────────────────

final activeDriversProvider = FutureProvider<List<DriverModel>>((ref) async {
  final adminService = ref.watch(adminServiceProvider);
  return adminService.getActiveDrivers();
});

// ─── All Drivers ───────────────────────────────────────────

/// Query parameters for the admin drivers list: server-side search
/// (name/phone/plate) + page size. The page grows [limit] on load-more
/// instead of downloading the whole drivers table (F13).
class AdminDriversQuery {
  const AdminDriversQuery({this.search, this.limit = 50});

  final String? search;
  final int limit;

  @override
  bool operator ==(Object other) =>
      other is AdminDriversQuery &&
      other.search == search &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(search, limit);
}

/// Debounces the drivers free-text search so every keystroke does not
/// fire a query.
final adminDriversSearchProvider =
    NotifierProvider<AdminDriversSearchNotifier, String>(
      AdminDriversSearchNotifier.new,
    );

class AdminDriversSearchNotifier extends Notifier<String> {
  Timer? _debounce;

  @override
  String build() => '';

  void update(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      state = value;
    });
  }
}

final allDriversProvider =
    FutureProvider.family<List<DriverModel>, AdminDriversQuery>((
      ref,
      query,
    ) async {
      final adminService = ref.watch(adminServiceProvider);
      return adminService.getAllDrivers(
        search: query.search,
        limit: query.limit,
      );
    });

// ─── Recent Deliveries ─────────────────────────────────────

final recentDeliveriesProvider =
    FutureProvider.family<List<DeliveryModel>, String?>((
      ref,
      serviceType,
    ) async {
      final adminService = ref.watch(adminServiceProvider);
      return adminService.getRecentDeliveries(serviceType: serviceType);
    });

// ─── Revenue Chart ─────────────────────────────────────────

final revenueChartProvider = FutureProvider.family<List<RevenueData>, int>((
  ref,
  days,
) async {
  final adminService = ref.watch(adminServiceProvider);
  return adminService.getRevenueChart(days: days);
});

// ─── Peak Hours ────────────────────────────────────────────

final peakHoursProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final adminService = ref.watch(adminServiceProvider);
  return adminService.getPeakHours();
});

// ─── Top Merchants ─────────────────────────────────────────

final topMerchantsProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final adminService = ref.watch(adminServiceProvider);
  return adminService.getTopMerchants();
});

// ─── Driver Performance ────────────────────────────────────

final driverPerformanceProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final adminService = ref.watch(adminServiceProvider);
  return adminService.getDriverPerformance();
});

// ─── Verification Requests ─────────────────────────────────

final verificationRequestsProvider = FutureProvider<List<VerificationRequest>>((
  ref,
) async {
  final adminService = ref.watch(adminServiceProvider);
  return adminService.getVerificationRequests();
});

/// Documents for one verification request, loaded per card.
final verificationDocumentsProvider =
    FutureProvider.family<VerificationDocuments, String>((ref, userId) async {
      final adminService = ref.watch(adminServiceProvider);
      return adminService.getVerificationDocuments(userId);
    });

// ─── Order status counts (502) ─────────────────────────────

/// Counts for the orders stat cards. "active" = every status except delivered and cancelled
/// (pending, confirmed, preparing, ready, delivering).
class AdminOrderCounts {
  const AdminOrderCounts({
    this.total = 0,
    this.active = 0,
    this.cancelled = 0,
    this.today = 0,
  });

  final int total;
  final int active;
  final int cancelled;
  final int today;

  /// Parses the rows of admin_order_status_counts() (status, total, today).
  factory AdminOrderCounts.fromRows(List<dynamic> rows) {
    var total = 0, active = 0, cancelled = 0, today = 0;
    for (final r in rows) {
      final m = Map<String, dynamic>.from(r as Map);
      final t = (m['total'] as num?)?.toInt() ?? 0;
      total += t;
      today += (m['today'] as num?)?.toInt() ?? 0;
      switch (m['status']) {
        case 'cancelled':
          cancelled += t;
        case 'delivered':
          break;
        case 'pending':
        case 'confirmed':
        case 'preparing':
        case 'ready':
        case 'delivering':
          active += t;
        default:
          // Unknown status: counted in `total` above, but in neither
          // `active` nor `cancelled` — previously it inflated the
          // in-progress card and hid the real state (F7).
          break;
      }
    }
    return AdminOrderCounts(
      total: total,
      active: active,
      cancelled: cancelled,
      today: today,
    );
  }
}

/// One RPC per load (and per explicit refresh).
final adminOrderCountsProvider = FutureProvider.autoDispose<AdminOrderCounts>((
  ref,
) async {
  final client = ref.watch(supabaseClientProvider);
  final response = await client.rpc('admin_order_status_counts');
  return AdminOrderCounts.fromRows((response as List?) ?? const []);
});

/// Whether the signed-in admin holds [permission] (server truth through
/// admin_has_permission: owner always, scoped admins by grant). Used only to
/// hide actions the server would refuse; the RPCs stay the authority. While
/// loading or on error the answer is false, so a control never flashes in.
final adminCanProvider = FutureProvider.autoDispose.family<bool, String>((
  ref,
  permission,
) async {
  final client = ref.watch(supabaseClientProvider);
  try {
    final r = await client.rpc(
      'admin_has_permission',
      params: {'p_permission': permission},
    );
    return r == true;
  } catch (_) {
    return false;
  }
});
