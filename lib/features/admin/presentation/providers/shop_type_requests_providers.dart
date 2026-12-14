import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/features/admin/shop_type_requests/data/shop_type_requests_repository.dart';
import 'package:delwaqty/features/admin/shop_type_requests/domain/shop_type_request.dart';

/// Shop-type request queue providers, backed by the
/// `admin_list_shop_type_requests` / `admin_decide_shop_type_request`
/// RPCs. Both doors require MERCHANT_EDIT and a region scope
/// server-side; the route gate only hides the entry point.
///
/// Until the migration that creates those RPCs is applied, every
/// call refuses with PGRST202 and the page shows its "not available
/// yet" state — the queue is safe to ship ahead of the server.

final shopTypeRequestsRepositoryProvider = Provider<ShopTypeRequestsRepository>(
  (ref) => SupabaseShopTypeRequestsRepository(),
);

/// One status bucket of the queue, paged 50 at a time.
class ShopTypeRequestsState {
  const ShopTypeRequestsState({
    required this.items,
    required this.hasMore,
    this.loadingMore = false,
    this.transientError,
    this.transientErrorSeq = 0,
  });

  final List<ShopTypeRequest> items;

  /// True while the last page came back full, so another page may
  /// exist. A short page ends the list.
  final bool hasMore;

  final bool loadingMore;

  /// A load-more or refresh failure that did not cost the admin the
  /// rows already on screen. [transientErrorSeq] bumps per failure
  /// so the page can announce each one exactly once.
  final ShopTypeRequestError? transientError;
  final int transientErrorSeq;

  ShopTypeRequestsState copyWith({
    List<ShopTypeRequest>? items,
    bool? hasMore,
    bool? loadingMore,
    ShopTypeRequestError? transientError,
    int? transientErrorSeq,
  }) {
    return ShopTypeRequestsState(
      items: items ?? this.items,
      hasMore: hasMore ?? this.hasMore,
      loadingMore: loadingMore ?? this.loadingMore,
      transientError: transientError ?? this.transientError,
      transientErrorSeq: transientErrorSeq ?? this.transientErrorSeq,
    );
  }
}

class ShopTypeRequestsNotifier extends AsyncNotifier<ShopTypeRequestsState> {
  ShopTypeRequestsNotifier(this.status);

  /// The bucket this instance serves: 'pending', 'approved' or
  /// 'rejected'.
  final String status;

  static const int pageSize = 50;

  ShopTypeRequestsRepository get _repo =>
      ref.read(shopTypeRequestsRepositoryProvider);

  @override
  Future<ShopTypeRequestsState> build() async {
    final items = await _repo.list(status: status, limit: pageSize, offset: 0);
    return ShopTypeRequestsState(
      items: items,
      hasMore: items.length >= pageSize,
    );
  }

  /// Re-reads the first page. A failed refresh keeps the rows on
  /// screen and reports through [ShopTypeRequestsState.transientError]
  /// instead of replacing the queue with an error page.
  Future<void> refresh() async {
    try {
      final items = await _repo.list(
        status: status,
        limit: pageSize,
        offset: 0,
      );
      state = AsyncData(
        ShopTypeRequestsState(items: items, hasMore: items.length >= pageSize),
      );
    } catch (e) {
      final current = state.value;
      if (current == null) {
        state = AsyncError(e, StackTrace.current);
      } else {
        state = AsyncData(
          current.copyWith(
            transientError: shopTypeRequestErrorOf(e),
            transientErrorSeq: current.transientErrorSeq + 1,
          ),
        );
      }
    }
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || current.loadingMore || !current.hasMore) return;
    state = AsyncData(current.copyWith(loadingMore: true));
    try {
      final page = await _repo.list(
        status: status,
        limit: pageSize,
        offset: current.items.length,
      );
      state = AsyncData(
        current.copyWith(
          items: [...current.items, ...page],
          hasMore: page.length >= pageSize,
          loadingMore: false,
        ),
      );
    } catch (e) {
      state = AsyncData(
        current.copyWith(
          loadingMore: false,
          transientError: shopTypeRequestErrorOf(e),
          transientErrorSeq: current.transientErrorSeq + 1,
        ),
      );
    }
  }

  /// Sends one decision. Returns null on success; on refusal returns
  /// the mapped error so the dialog can keep a fixable refusal
  /// ('Not a cashier type') on screen. A refusal that means the row
  /// moved (already decided / gone) refreshes the queue first.
  Future<ShopTypeRequestError?> decide({
    required ShopTypeRequest request,
    required bool approve,
    String? type,
    String? note,
  }) async {
    try {
      await _repo.decide(
        requestId: request.id,
        approve: approve,
        type: type,
        note: note,
      );
      await refresh();
      return null;
    } catch (e) {
      final error = shopTypeRequestErrorOf(e);
      if (shopTypeRequestErrorNeedsRefresh(error)) {
        await refresh();
      }
      return error;
    }
  }
}

final shopTypeRequestsProvider = AsyncNotifierProvider.autoDispose
    .family<ShopTypeRequestsNotifier, ShopTypeRequestsState, String>(
      ShopTypeRequestsNotifier.new,
    );
