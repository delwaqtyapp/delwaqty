import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/admin/orders/data/admin_orders_api.dart';
import 'package:delwaqty/features/admin/orders/domain/entities/admin_order.dart';

final adminOrdersApiProvider = Provider<AdminOrdersApi>((ref) {
  return AdminOrdersApi(Supabase.instance.client);
});

/// The filters the list screen applies. A new instance is emitted on every
/// change, so the list provider refetches.
class AdminOrderFilters {
  const AdminOrderFilters({
    this.status,
    this.from,
    this.to,
    this.search,
    this.merchantId,
    this.customerId,
    this.regionId,
    this.limit = 50,
    this.offset = 0,
  });

  final String? status;
  final DateTime? from;
  final DateTime? to;
  final String? search;
  final String? merchantId;
  final String? customerId;
  final String? regionId;
  final int limit;
  final int offset;

  AdminOrderFilters copyWith({
    String? status,
    bool clearStatus = false,
    DateTime? from,
    DateTime? to,
    String? search,
    int? offset,
  }) {
    return AdminOrderFilters(
      status: clearStatus ? null : (status ?? this.status),
      from: from ?? this.from,
      to: to ?? this.to,
      search: search ?? this.search,
      merchantId: merchantId,
      customerId: customerId,
      regionId: regionId,
      limit: limit,
      offset: offset ?? this.offset,
    );
  }
}

class AdminOrderFiltersNotifier extends Notifier<AdminOrderFilters> {
  @override
  AdminOrderFilters build() => const AdminOrderFilters();

  void setStatus(String? status) {
    state = status == null
        ? state.copyWith(clearStatus: true, offset: 0)
        : state.copyWith(status: status, offset: 0);
  }

  void setSearch(String value) {
    state = state.copyWith(search: value, offset: 0);
  }

  void setRange(DateTime? from, DateTime? to) {
    state = AdminOrderFilters(
      status: state.status,
      from: from,
      to: to,
      search: state.search,
      merchantId: state.merchantId,
      customerId: state.customerId,
      regionId: state.regionId,
      limit: state.limit,
    );
  }

  void nextPage() {
    state = state.copyWith(offset: state.offset + state.limit);
  }

  void previousPage() {
    final next = state.offset - state.limit;
    state = state.copyWith(offset: next < 0 ? 0 : next);
  }

  void reset() {
    state = const AdminOrderFilters();
  }
}

final adminOrderFiltersProvider =
    NotifierProvider<AdminOrderFiltersNotifier, AdminOrderFilters>(
      AdminOrderFiltersNotifier.new,
    );

final adminOrdersProvider = FutureProvider<AdminOrderPage>((ref) async {
  final filters = ref.watch(adminOrderFiltersProvider);
  return ref
      .read(adminOrdersApiProvider)
      .listOrders(
        status: filters.status,
        from: filters.from,
        to: filters.to,
        search: filters.search,
        merchantId: filters.merchantId,
        customerId: filters.customerId,
        regionId: filters.regionId,
        limit: filters.limit,
        offset: filters.offset,
      );
});

final adminOrderDetailProvider =
    FutureProvider.family<AdminOrderDetail?, String>((ref, orderId) {
      return ref.read(adminOrdersApiProvider).orderDetail(orderId);
    });

/// The actions invalidate the list and the detail so a cancel or a reassign is
/// visible immediately, on the row and in the audit section.
final adminForceCancelProvider =
    Provider<
      Future<AdminActionResult> Function({
        required String orderId,
        required String reason,
      })
    >((ref) {
      return ({required String orderId, required String reason}) async {
        final result = await ref
            .read(adminOrdersApiProvider)
            .forceCancel(orderId: orderId, reason: reason);
        if (result.ok) {
          ref.invalidate(adminOrdersProvider);
          ref.invalidate(adminOrderDetailProvider(orderId));
        }
        return result;
      };
    });

final adminReassignProvider =
    Provider<
      Future<AdminActionResult> Function({
        required String orderId,
        required String driverId,
        required String reason,
      })
    >((ref) {
      return ({
        required String orderId,
        required String driverId,
        required String reason,
      }) async {
        final result = await ref
            .read(adminOrdersApiProvider)
            .reassign(orderId: orderId, driverId: driverId, reason: reason);
        if (result.ok) {
          ref.invalidate(adminOrdersProvider);
          ref.invalidate(adminOrderDetailProvider(orderId));
        }
        return result;
      };
    });
