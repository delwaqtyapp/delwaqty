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

  /// Bumped by every forbidden write (see [_landForbidden]). A
  /// load whose list call was issued before the refusal landed
  /// must not resurrect the refused rows when it completes
  /// successfully afterwards: the refusal is the server's last
  /// authoritative answer until a load issued after it succeeds.
  /// Kept apart from [_generation] because a refresh bumps the
  /// generation at its start, before any answer lands — build()
  /// must tell "a refresh started" apart from "a refusal landed".
  int _forbiddenSeq = 0;

  /// Lands a forbidden answer as the state, invalidating every
  /// older in-flight success write: the generation bump makes a
  /// stale refresh/load-more drop its write, and the forbidden
  /// sequence bump makes an in-flight build() re-throw this
  /// refusal instead of returning its older rows. A load started
  /// after this write captures the new counters and still
  /// recovers on success.
  void _landForbidden(Object error) {
    _generation++;
    _forbiddenSeq++;
    state = AsyncError(error, StackTrace.current);
  }

  ShopTypeRequestsRepository get _repo =>
      ref.read(shopTypeRequestsRepositoryProvider);

  static bool _isForbidden(ShopTypeRequestError error) =>
      error == ShopTypeRequestError.forbidden ||
      error == ShopTypeRequestError.outsideRegion;

  @override
  Future<ShopTypeRequestsState> build() async {
    // A forbidden answer is sticky until a load actually succeeds.
    // On a rebuild (the page's Retry invalidates this provider)
    // the framework carries the previous error on the loading
    // state; capture it so a generic build failure cannot
    // downgrade the refusal into an error page over retained,
    // actionable rows.
    final previousError = state.error;
    final stickyForbidden =
        previousError != null &&
            _isForbidden(shopTypeRequestErrorOf(previousError))
        ? previousError
        : null;
    final generationAtStart = _generation;
    final forbiddenSeqAtStart = _forbiddenSeq;
    try {
      final items = await _repo.list(
        status: status,
        limit: pageSize,
        offset: 0,
      );
      if (_forbiddenSeq != forbiddenSeqAtStart) {
        // A forbidden answer landed while this build was in
        // flight (the toolbar refresh and the row actions stay
        // tappable during the initial/Retry load). This build's
        // list call was issued before that refusal, so returning
        // its rows would resurrect refused, actionable rows over
        // the server's last authoritative answer. Re-throw the
        // refusal that landed. A refusal that already existed at
        // build start does not move the sequence, so the Retry
        // recovery — pre-existing forbidden plus a successful
        // rebuild returns the rows — keeps working.
        final landed = state;
        if (landed is AsyncData<ShopTypeRequestsState>) {
          // A load issued after the refusal already recovered
          // the rows; its answer is newer than this build's.
          return landed.value;
        }
        final landedError = state.error;
        if (landedError != null &&
            _isForbidden(shopTypeRequestErrorOf(landedError))) {
          throw landedError;
        }
        throw stickyForbidden ??
            StateError('forbidden landed during build without an error state');
      }
      if (generationAtStart != _generation) {
        // A refresh or a row removal landed a newer data state
        // while this build was in flight; its rows are newer
        // than this build's, so keep them instead of overwriting
        // with the older snapshot. When nothing has landed yet
        // (a refresh still in flight), this build's success is
        // the latest landed answer and returns normally.
        final landed = state;
        if (landed is AsyncData<ShopTypeRequestsState>) return landed.value;
      }
      return ShopTypeRequestsState(
        items: items,
        hasMore: items.length >= pageSize,
      );
    } catch (e) {
      if (_isForbidden(shopTypeRequestErrorOf(e))) {
        // This build's own refusal is a new authoritative answer:
        // invalidate older in-flight success writes (a refresh
        // issued during the build) the same way a landed refusal
        // does. The sticky re-throw below is not a new refusal,
        // so it must not invalidate a recovery load issued after
        // the original one.
        _generation++;
        _forbiddenSeq++;
        rethrow;
      }
      if (stickyForbidden != null) {
        throw stickyForbidden;
      }
      rethrow;
    }
  }

  /// Re-reads the first page. A failed refresh keeps the rows on
  /// screen and reports through [ShopTypeRequestsState.transientError]
  /// instead of replacing the queue with an error page — except a
  /// forbidden answer, which replaces the list with the forbidden
  /// state: rows the server just refused must not stay actionable.
  /// Forbidden is sticky until a load actually succeeds: while the
  /// state carries a forbidden refusal, a generic failure (a
  /// dropped socket, say) leaves the refusal in place instead of
  /// restoring the refused rows through the transient path.
  Future<void> refresh() async {
    final generation = ++_generation;
    try {
      final items = await _repo.list(
        status: status,
        limit: pageSize,
        offset: 0,
      );
      // Riverpod 3 throws on state/ref use after disposal (a tab
      // switch disposes this bucket), and a newer refresh, row
      // removal or forbidden answer owns the state now — the
      // forbidden write bumps the generation too, so a refresh
      // whose list call predates a refusal drops its success
      // instead of resurrecting the refused rows.
      if (!ref.mounted || generation != _generation) return;
      state = AsyncData(
        ShopTypeRequestsState(items: items, hasMore: items.length >= pageSize),
      );
    } catch (e) {
      if (!ref.mounted || generation != _generation) return;
      final error = shopTypeRequestErrorOf(e);
      final previousError = state.error;
      final wasForbidden =
          previousError != null &&
          _isForbidden(shopTypeRequestErrorOf(previousError));
      if (_isForbidden(error)) {
        _landForbidden(e);
      } else if (wasForbidden) {
        // Keep the forbidden error state untouched: the page
        // keeps showing the refusal, and only a successful load
        // brings rows back.
        return;
      } else if (state.value == null) {
        state = AsyncError(e, StackTrace.current);
      } else {
        final current = state.value!;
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
    // Rows retained under an error state are not actionable, so
    // load-more only ever runs from a data state. Without this,
    // the loadingMore write below would resurrect refused rows.
    if (state.hasError) return;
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
      // A forbidden answer landed while this page was in flight:
      // its write bumps the generation (checked above), and this
      // error check is the second barrier — appending would
      // resurrect the refused rows, so drop the write.
      if (state.hasError) return;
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
        _landForbidden(e);
        return;
      }
      final previousError = state.error;
      if (previousError != null &&
          _isForbidden(shopTypeRequestErrorOf(previousError))) {
        // Forbidden is sticky: keep the refusal instead of
        // restoring refused rows through the transient path.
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
    _generation++;
    // Under an error state the retained rows are not on screen;
    // writing AsyncData here would resurrect them. The follow-up
    // refresh decides what shows next.
    if (state.hasError) return;
    final current = state.value;
    if (current == null) return;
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
        _landForbidden(e);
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
      // No automatic retry: every build failure here is an
      // authoritative server answer (forbidden, not-yet-deployed)
      // or a failure the admin retries explicitly from the error
      // state. Riverpod's default retry would re-ask the server
      // up to ten times with backoff and keep `.future` pending
      // for the whole sequence, which no consumer of this queue
      // wants.
      retry: (retryCount, error) => null,
    );
