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
  /// so the page can announce each one exactly once. A forbidden
  /// answer never lands here: it replaces the list with the
  /// forbidden state instead of leaving actionable rows on screen.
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

  /// Bumped by every refresh and every local row removal. A
  /// load-more (or an older refresh) that completes after the
  /// generation moved drops its write instead of overwriting the
  /// newer list with its captured snapshot.
  int _generation = 0;

  ShopTypeRequestsRepository get _repo =>
      ref.read(shopTypeRequestsRepositoryProvider);

  static bool _isForbidden(ShopTypeRequestError error) =>
      error == ShopTypeRequestError.forbidden ||
      error == ShopTypeRequestError.outsideRegion;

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
  /// instead of replacing the queue with an error page — except a
  /// forbidden answer, which replaces the list with the forbidden
  /// state: rows the server just refused must not stay actionable.
  Future<void> refresh() async {
    final generation = ++_generation;
    try {
      final items = await _repo.list(
        status: status,
        limit: pageSize,
        offset: 0,
      );
      // Riverpod 3 throws on state/ref use after disposal (a tab
      // switch disposes this bucket), and a newer refresh or row
      // removal owns the state now — drop this write either way.
      if (!ref.mounted || generation != _generation) return;
      state = AsyncData(
        ShopTypeRequestsState(items: items, hasMore: items.length >= pageSize),
      );
    } catch (e) {
      if (!ref.mounted || generation != _generation) return;
      final error = shopTypeRequestErrorOf(e);
      final current = state.value;
      if (_isForbidden(error) || current == null) {
        state = AsyncError(e, StackTrace.current);
      } else {
        state = AsyncData(
          current.copyWith(
            loadingMore: false,
            transientError: error,
            transientErrorSeq: current.transientErrorSeq + 1,
          ),
        );
      }
    }
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || current.loadingMore || !current.hasMore) return;
    final generation = _generation;
    state = AsyncData(current.copyWith(loadingMore: true));
    try {
      final page = await _repo.list(
        status: status,
        limit: pageSize,
        offset: current.items.length,
      );
      // A refresh or a row removal landed while this page was in
      // flight: appending the stale page would resurrect rows the
      // refresh already replaced. The generation check drops it.
      if (!ref.mounted || generation != _generation) return;
      final latest = state.value;
      if (latest == null) return;
      state = AsyncData(
        latest.copyWith(
          items: [...latest.items, ...page],
          hasMore: page.length >= pageSize,
          loadingMore: false,
        ),
      );
    } catch (e) {
      if (!ref.mounted || generation != _generation) return;
      final error = shopTypeRequestErrorOf(e);
      if (_isForbidden(error)) {
        state = AsyncError(e, StackTrace.current);
        return;
      }
      final latest = state.value;
      if (latest == null) return;
      state = AsyncData(
        latest.copyWith(
          loadingMore: false,
          transientError: error,
          transientErrorSeq: latest.transientErrorSeq + 1,
        ),
      );
    }
  }

  /// Drops one row from the list locally. A decided (or vanished)
  /// request must stop being actionable the moment the server says
  /// so, whether or not the follow-up reload succeeds; the
  /// generation bump also keeps an older in-flight refresh from
  /// resurrecting it.
  void _removeRow(String requestId) {
    if (!ref.mounted) return;
    final current = state.value;
    if (current == null) return;
    _generation++;
    state = AsyncData(
      current.copyWith(
        items: current.items.where((r) => r.id != requestId).toList(),
      ),
    );
  }

  /// Sends one decision. Returns null on success; on refusal returns
  /// the mapped error so the dialog can keep a fixable refusal
  /// ('Not a cashier type') on screen. A refusal that means the row
  /// moved (already decided / gone) removes the row and refreshes
  /// the queue. A forbidden answer replaces the list with the
  /// forbidden state, matching the initial-load behaviour.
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
      if (!ref.mounted) return null;
      _removeRow(request.id);
      await refresh();
      return null;
    } catch (e) {
      final error = shopTypeRequestErrorOf(e);
      if (!ref.mounted) return error;
      if (_isForbidden(error)) {
        state = AsyncError(e, StackTrace.current);
      } else if (shopTypeRequestErrorNeedsRefresh(error)) {
        _removeRow(request.id);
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
