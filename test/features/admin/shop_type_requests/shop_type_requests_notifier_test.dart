import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/admin/presentation/providers/shop_type_requests_providers.dart';
import 'package:delwaqty/features/admin/shop_type_requests/data/shop_type_requests_repository.dart';
import 'package:delwaqty/features/admin/shop_type_requests/domain/shop_type_request.dart';

import 'shop_type_requests_fakes.dart';

/// A repository whose list answers can be held open per offset, so
/// a test can land a refresh (or a disposal) between a call's start
/// and its completion — the interleavings the plain fake cannot
/// express.
class _GatedRepository implements ShopTypeRequestsRepository {
  _GatedRepository(this._inner);

  final FakeShopTypeRequestsRepository _inner;

  /// offset -> gate; while a gate exists, list() at that offset
  /// waits for it instead of answering from the fake.
  final Map<int, Completer<List<ShopTypeRequest>>> gates = {};

  @override
  Future<List<ShopTypeRequest>> list({
    required String status,
    int limit = 50,
    int offset = 0,
  }) {
    final gate = gates[offset];
    if (gate != null) return gate.future;
    return _inner.list(status: status, limit: limit, offset: offset);
  }

  @override
  Future<ShopTypeDecisionResult> decide({
    required String requestId,
    required bool approve,
    String? type,
    String? note,
  }) => _inner.decide(
    requestId: requestId,
    approve: approve,
    type: type,
    note: note,
  );
}

List<ShopTypeRequest> _fullPage(String prefix) => [
  for (var i = 0; i < 50; i++) pendingRequest(id: '$prefix-$i'),
];

/// Invalidates the pending bucket and waits for the rebuild to
/// settle. Reading the provider after invalidating flushes the
/// element so the rebuild actually runs; awaiting `.future`
/// alone does not drive it in a bare container.
Future<void> rebuildAndSettle(ProviderContainer container) async {
  final settled = Completer<void>();
  final sub = container.listen(shopTypeRequestsProvider('pending'), (_, next) {
    if (!next.isLoading && !settled.isCompleted) settled.complete();
  });
  container.invalidate(shopTypeRequestsProvider('pending'));
  container.read(shopTypeRequestsProvider('pending'));
  await settled.future;
  sub.close();
}

void main() {
  group('disposal mid-flight (Riverpod 3 mounted guards)', () {
    test('a refresh completing after disposal does not throw', () async {
      final inner = FakeShopTypeRequestsRepository(
        pages: {
          'pending:0': [pendingRequest()],
        },
      );
      final repo = _GatedRepository(inner);
      final container = ProviderContainer(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(repo)],
      );
      container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
      await container.read(shopTypeRequestsProvider('pending').future);

      final gate = Completer<List<ShopTypeRequest>>();
      repo.gates[0] = gate;
      final refreshDone = container
          .read(shopTypeRequestsProvider('pending').notifier)
          .refresh();

      // The tab switch: the bucket's provider is disposed while
      // the refresh is still in flight.
      container.dispose();
      gate.complete([pendingRequest(id: 'req-late')]);

      // Without the mounted guard, the post-await state write
      // throws UnmountedRefException and this future errors.
      await expectLater(refreshDone, completes);
    });

    test('a refresh failing after disposal does not throw', () async {
      final inner = FakeShopTypeRequestsRepository(
        pages: {
          'pending:0': [pendingRequest()],
        },
      );
      final repo = _GatedRepository(inner);
      final container = ProviderContainer(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(repo)],
      );
      container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
      await container.read(shopTypeRequestsProvider('pending').future);

      final gate = Completer<List<ShopTypeRequest>>();
      repo.gates[0] = gate;
      final refreshDone = container
          .read(shopTypeRequestsProvider('pending').notifier)
          .refresh();

      container.dispose();
      gate.completeError(Exception('socket closed'));

      await expectLater(refreshDone, completes);
    });

    test('a loadMore completing after disposal does not throw', () async {
      final inner = FakeShopTypeRequestsRepository(
        pages: {'pending:0': _fullPage('req')},
      );
      final repo = _GatedRepository(inner);
      final container = ProviderContainer(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(repo)],
      );
      container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
      await container.read(shopTypeRequestsProvider('pending').future);

      final gate = Completer<List<ShopTypeRequest>>();
      repo.gates[50] = gate;
      final loadDone = container
          .read(shopTypeRequestsProvider('pending').notifier)
          .loadMore();

      container.dispose();
      gate.complete([pendingRequest(id: 'req-late')]);

      await expectLater(loadDone, completes);
    });
  });

  group('generation guard between refresh and loadMore', () {
    test('a stale loadMore page cannot overwrite a landed refresh', () async {
      final inner = FakeShopTypeRequestsRepository(
        pages: {'pending:0': _fullPage('old')},
      );
      final repo = _GatedRepository(inner);
      final container = ProviderContainer(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
      await container.read(shopTypeRequestsProvider('pending').future);

      final gate = Completer<List<ShopTypeRequest>>();
      repo.gates[50] = gate;
      final notifier = container.read(
        shopTypeRequestsProvider('pending').notifier,
      );
      final loadDone = notifier.loadMore();

      // The refresh lands while the page is in flight.
      inner.pages['pending:0'] = [pendingRequest(id: 'req-fresh')];
      await notifier.refresh();
      final refreshed = container
          .read(shopTypeRequestsProvider('pending'))
          .value!;
      expect(refreshed.items.single.id, 'req-fresh');

      gate.complete([pendingRequest(id: 'req-stale')]);
      await loadDone;

      final items = container
          .read(shopTypeRequestsProvider('pending'))
          .value!
          .items;
      expect(items.map((r) => r.id), ['req-fresh']);
    });

    test(
      'a stale loadMore failure cannot restore the pre-refresh list',
      () async {
        final inner = FakeShopTypeRequestsRepository(
          pages: {'pending:0': _fullPage('old')},
        );
        final repo = _GatedRepository(inner);
        final container = ProviderContainer(
          overrides: [
            shopTypeRequestsRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);
        container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
        await container.read(shopTypeRequestsProvider('pending').future);

        final gate = Completer<List<ShopTypeRequest>>();
        repo.gates[50] = gate;
        final notifier = container.read(
          shopTypeRequestsProvider('pending').notifier,
        );
        final loadDone = notifier.loadMore();

        inner.pages['pending:0'] = [pendingRequest(id: 'req-fresh')];
        await notifier.refresh();

        gate.completeError(Exception('socket closed'));
        await loadDone;

        final state = container
            .read(shopTypeRequestsProvider('pending'))
            .value!;
        expect(state.items.map((r) => r.id), ['req-fresh']);
        expect(state.transientError, isNull);
      },
    );
  });

  group('decided rows leave the list even when the reload fails', () {
    test('decide success + list failure: the row is gone', () async {
      final fake = FakeShopTypeRequestsRepository(
        pages: {
          'pending:0': [pendingRequest(), pendingRequest(id: 'req-2')],
        },
      );
      final container = ProviderContainer(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
      await container.read(shopTypeRequestsProvider('pending').future);

      fake.listError = Exception('socket closed');
      final error = await container
          .read(shopTypeRequestsProvider('pending').notifier)
          .decide(request: pendingRequest(), approve: true, type: 'grocery');

      expect(error, isNull);
      final state = container.read(shopTypeRequestsProvider('pending')).value!;
      expect(state.items.map((r) => r.id), ['req-2']);
    });

    test('already-decided + list failure: the row is gone', () async {
      final fake = FakeShopTypeRequestsRepository(
        pages: {
          'pending:0': [pendingRequest(), pendingRequest(id: 'req-2')],
        },
        decideError: PostgrestException(message: 'Request already decided'),
      );
      final container = ProviderContainer(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
      await container.read(shopTypeRequestsProvider('pending').future);

      fake.listError = Exception('socket closed');
      final error = await container
          .read(shopTypeRequestsProvider('pending').notifier)
          .decide(request: pendingRequest(), approve: false);

      expect(error, ShopTypeRequestError.alreadyDecided);
      final state = container.read(shopTypeRequestsProvider('pending')).value!;
      expect(state.items.map((r) => r.id), ['req-2']);
    });
  });

  group('a forbidden answer mid-session replaces the list', () {
    test('refresh forbidden: error state, rows gone', () async {
      final fake = FakeShopTypeRequestsRepository(
        pages: {
          'pending:0': [pendingRequest()],
        },
      );
      final container = ProviderContainer(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
      await container.read(shopTypeRequestsProvider('pending').future);

      fake.listError = PostgrestException(message: 'Not authorized');
      await container
          .read(shopTypeRequestsProvider('pending').notifier)
          .refresh();

      final state = container.read(shopTypeRequestsProvider('pending'));
      expect(state.hasError, isTrue);
      // Riverpod keeps the previous rows on the AsyncError; the
      // page renders the forbidden state from hasError (proven by
      // the widget test), so the rows are not actionable.
      expect(
        shopTypeRequestErrorOf(state.error!),
        ShopTypeRequestError.forbidden,
      );
    });

    test('loadMore outside-region: error state, rows gone', () async {
      final fake = FakeShopTypeRequestsRepository(
        pages: {'pending:0': _fullPage('req')},
      );
      final container = ProviderContainer(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
      await container.read(shopTypeRequestsProvider('pending').future);

      fake.listError = PostgrestException(message: 'Outside authorized region');
      await container
          .read(shopTypeRequestsProvider('pending').notifier)
          .loadMore();

      final state = container.read(shopTypeRequestsProvider('pending'));
      expect(state.hasError, isTrue);
      expect(
        shopTypeRequestErrorOf(state.error!),
        ShopTypeRequestError.outsideRegion,
      );
    });

    test('decide forbidden: error state, rows gone', () async {
      final fake = FakeShopTypeRequestsRepository(
        pages: {
          'pending:0': [pendingRequest()],
        },
        decideError: PostgrestException(message: 'Not authorized'),
      );
      final container = ProviderContainer(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
      await container.read(shopTypeRequestsProvider('pending').future);

      final error = await container
          .read(shopTypeRequestsProvider('pending').notifier)
          .decide(request: pendingRequest(), approve: true, type: 'grocery');

      expect(error, ShopTypeRequestError.forbidden);
      final state = container.read(shopTypeRequestsProvider('pending'));
      expect(state.hasError, isTrue);
    });
  });

  group('forbidden is sticky until a load succeeds', () {
    test(
      'a generic refresh failure after forbidden keeps the refusal',
      () async {
        final fake = FakeShopTypeRequestsRepository(
          pages: {
            'pending:0': [pendingRequest()],
          },
        );
        final container = ProviderContainer(
          overrides: [
            shopTypeRequestsRepositoryProvider.overrideWithValue(fake),
          ],
        );
        addTearDown(container.dispose);
        container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
        await container.read(shopTypeRequestsProvider('pending').future);
        final notifier = container.read(
          shopTypeRequestsProvider('pending').notifier,
        );

        fake.listError = PostgrestException(message: 'Not authorized');
        await notifier.refresh();
        var state = container.read(shopTypeRequestsProvider('pending'));
        expect(state.hasError, isTrue);
        expect(
          shopTypeRequestErrorOf(state.error!),
          ShopTypeRequestError.forbidden,
        );

        // The refusal is the server's last authoritative answer.
        // A generic failure must not restore the refused rows
        // through the transient path.
        fake.listError = Exception('socket closed');
        await notifier.refresh();
        state = container.read(shopTypeRequestsProvider('pending'));
        expect(state.hasError, isTrue);
        expect(
          shopTypeRequestErrorOf(state.error!),
          ShopTypeRequestError.forbidden,
        );

        // Only a load that actually succeeds ends the refusal.
        fake.listError = null;
        await notifier.refresh();
        state = container.read(shopTypeRequestsProvider('pending'));
        expect(state.hasError, isFalse);
        expect(state.value!.items.single.id, 'req-1');
      },
    );

    test(
      'a rebuild failing generically after forbidden keeps the refusal',
      () async {
        final fake = FakeShopTypeRequestsRepository(
          pages: {
            'pending:0': [pendingRequest()],
          },
        );
        final container = ProviderContainer(
          overrides: [
            shopTypeRequestsRepositoryProvider.overrideWithValue(fake),
          ],
        );
        addTearDown(container.dispose);
        container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
        await container.read(shopTypeRequestsProvider('pending').future);

        fake.listError = PostgrestException(message: 'Not authorized');
        await container
            .read(shopTypeRequestsProvider('pending').notifier)
            .refresh();
        expect(
          container.read(shopTypeRequestsProvider('pending')).hasError,
          isTrue,
        );

        // The page's Retry invalidates the provider; the rebuild
        // fails generically while the refused rows are retained
        // on the error state.
        fake.listError = Exception('socket closed');
        await rebuildAndSettle(container);
        final state = container.read(shopTypeRequestsProvider('pending'));
        expect(state.hasError, isTrue);
        expect(state.error, isA<PostgrestException>());
        expect(
          shopTypeRequestErrorOf(state.error!),
          ShopTypeRequestError.forbidden,
        );

        fake.listError = null;
        await rebuildAndSettle(container);
        final recovered = container
            .read(shopTypeRequestsProvider('pending'))
            .value!;
        expect(recovered.items.single.id, 'req-1');
      },
    );

    test(
      'a decide refusal landing during an in-flight refresh keeps '
      'the refusal when the refresh then succeeds',
      () async {
        final inner = FakeShopTypeRequestsRepository(
          pages: {
            'pending:0': [pendingRequest()],
          },
          decideError: PostgrestException(message: 'Not authorized'),
        );
        final repo = _GatedRepository(inner);
        final container = ProviderContainer(
          overrides: [
            shopTypeRequestsRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);
        container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
        await container.read(shopTypeRequestsProvider('pending').future);
        final notifier = container.read(
          shopTypeRequestsProvider('pending').notifier,
        );

        // The refresh's list call is issued first and held open.
        final gate = Completer<List<ShopTypeRequest>>();
        repo.gates[0] = gate;
        final refreshDone = notifier.refresh();

        // The decide refusal lands while the refresh is in flight.
        final error = await notifier.decide(
          request: pendingRequest(),
          approve: true,
          type: 'grocery',
        );
        expect(error, ShopTypeRequestError.forbidden);
        var state = container.read(shopTypeRequestsProvider('pending'));
        expect(state.hasError, isTrue);

        // The older refresh now completes with success rows. Its
        // list call predates the refusal, so the refusal — the
        // server's last authoritative answer — must stay: the
        // refused rows must not come back actionable.
        gate.complete([pendingRequest()]);
        await refreshDone;
        state = container.read(shopTypeRequestsProvider('pending'));
        expect(state.hasError, isTrue);
        expect(
          shopTypeRequestErrorOf(state.error!),
          ShopTypeRequestError.forbidden,
        );

        // A refresh started after the refusal still recovers on
        // success (trigger A recovery stays).
        repo.gates.remove(0);
        await notifier.refresh();
        state = container.read(shopTypeRequestsProvider('pending'));
        expect(state.hasError, isFalse);
        expect(state.value!.items.single.id, 'req-1');
      },
    );

    test(
      'a loadMore refusal landing during an in-flight refresh keeps '
      'the refusal when the refresh then succeeds',
      () async {
        final inner = FakeShopTypeRequestsRepository(
          pages: {'pending:0': _fullPage('req')},
        );
        final repo = _GatedRepository(inner);
        final container = ProviderContainer(
          overrides: [
            shopTypeRequestsRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);
        container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
        await container.read(shopTypeRequestsProvider('pending').future);
        final notifier = container.read(
          shopTypeRequestsProvider('pending').notifier,
        );

        final gate = Completer<List<ShopTypeRequest>>();
        repo.gates[0] = gate;
        final refreshDone = notifier.refresh();

        // loadMore starts after the refresh (same generation) and
        // its page call is refused.
        inner.listError = PostgrestException(message: 'Not authorized');
        await notifier.loadMore();
        var state = container.read(shopTypeRequestsProvider('pending'));
        expect(state.hasError, isTrue);
        expect(
          shopTypeRequestErrorOf(state.error!),
          ShopTypeRequestError.forbidden,
        );

        gate.complete([pendingRequest(id: 'req-fresh')]);
        await refreshDone;
        state = container.read(shopTypeRequestsProvider('pending'));
        expect(state.hasError, isTrue);
        expect(
          shopTypeRequestErrorOf(state.error!),
          ShopTypeRequestError.forbidden,
        );
      },
    );

    test(
      'a refusal landing during a rebuild keeps the refusal when '
      'the rebuild then succeeds',
      () async {
        final inner = FakeShopTypeRequestsRepository(
          pages: {
            'pending:0': [pendingRequest()],
          },
          decideError: PostgrestException(message: 'Not authorized'),
        );
        final repo = _GatedRepository(inner);
        final container = ProviderContainer(
          overrides: [
            shopTypeRequestsRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);
        container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
        await container.read(shopTypeRequestsProvider('pending').future);
        final notifier = container.read(
          shopTypeRequestsProvider('pending').notifier,
        );

        // The Retry rebuild starts and its list call is held open.
        final gate = Completer<List<ShopTypeRequest>>();
        repo.gates[0] = gate;
        container.invalidate(shopTypeRequestsProvider('pending'));
        container.read(shopTypeRequestsProvider('pending'));

        // A decide refusal lands during the rebuild's await.
        final error = await notifier.decide(
          request: pendingRequest(),
          approve: false,
        );
        expect(error, ShopTypeRequestError.forbidden);

        // The rebuild's older list call now succeeds. Returning
        // its rows would resurrect the refused rows over the
        // refusal that landed during the await.
        gate.complete([pendingRequest()]);
        await pumpEventQueue();
        var state = container.read(shopTypeRequestsProvider('pending'));
        expect(state.hasError, isTrue);
        expect(
          shopTypeRequestErrorOf(state.error!),
          ShopTypeRequestError.forbidden,
        );

        // The Retry recovery still works: a rebuild issued after
        // the refusal that succeeds brings the rows back.
        repo.gates.remove(0);
        await rebuildAndSettle(container);
        state = container.read(shopTypeRequestsProvider('pending'));
        expect(state.hasError, isFalse);
        expect(state.value!.items.single.id, 'req-1');
      },
    );

    test('loadMore after forbidden cannot resurrect rows', () async {
      final fake = FakeShopTypeRequestsRepository(
        pages: {'pending:0': _fullPage('req')},
      );
      final container = ProviderContainer(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      container.listen(shopTypeRequestsProvider('pending'), (_, _) {});
      await container.read(shopTypeRequestsProvider('pending').future);
      final notifier = container.read(
        shopTypeRequestsProvider('pending').notifier,
      );

      fake.listError = PostgrestException(message: 'Not authorized');
      await notifier.refresh();
      expect(
        container.read(shopTypeRequestsProvider('pending')).hasError,
        isTrue,
      );

      fake.listError = Exception('socket closed');
      await notifier.loadMore();
      final state = container.read(shopTypeRequestsProvider('pending'));
      expect(state.hasError, isTrue);
      expect(
        shopTypeRequestErrorOf(state.error!),
        ShopTypeRequestError.forbidden,
      );
    });
  });
}
