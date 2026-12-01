import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/features/_shared/device_lock/device_lock_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store extends SavedSessionStore {
  _Store(this._accounts, {this.fail = false});
  final List<SavedLoginAccount> _accounts;
  final bool fail;

  @override
  Future<List<SavedLoginAccount>> accounts() async {
    if (fail) throw StateError('storage unreadable');
    return _accounts;
  }
}

ProviderContainer _container({
  required AppFlavor flavor,
  required String? sessionUserId,
  required SavedSessionStore store,
}) {
  final c = ProviderContainer(
    overrides: [
      appFlavorProvider.overrideWithValue(flavor),
      persistedSessionUserIdProvider.overrideWithValue(sessionUserId),
      savedSessionStoreProvider.overrideWithValue(store),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

const _acct = SavedLoginAccount(userId: 'u1', label: 'a@example.com');

void main() {
  for (final flavor in [
    AppFlavor.admin,
    AppFlavor.driver,
    AppFlavor.provider,
  ]) {
    group('app lock at open ($flavor)', () {
      test('locks when the restored session is a saved account', () async {
        final c = _container(
          flavor: flavor,
          sessionUserId: 'u1',
          store: _Store([_acct]),
        );
        await c.read(deviceLockProvider.notifier).init();
        final s = c.read(deviceLockProvider);
        expect(s.hasDeviceAccount, isTrue);
        expect(s.unlocked, isFalse);
      });

      test('no lock when signed out', () async {
        final c = _container(
          flavor: flavor,
          sessionUserId: null,
          store: _Store([_acct]),
        );
        await c.read(deviceLockProvider.notifier).init();
        expect(c.read(deviceLockProvider).hasDeviceAccount, isFalse);
      });

      test(
        'no lock when the session account never turned fingerprint on',
        () async {
          final c = _container(
            flavor: flavor,
            sessionUserId: 'u2',
            store: _Store([_acct]),
          );
          await c.read(deviceLockProvider.notifier).init();
          expect(c.read(deviceLockProvider).hasDeviceAccount, isFalse);
        },
      );

      test('stays locked when saved accounts cannot be read', () async {
        final c = _container(
          flavor: flavor,
          sessionUserId: 'u1',
          store: _Store(const [], fail: true),
        );
        await c.read(deviceLockProvider.notifier).init();
        expect(c.read(deviceLockProvider).hasDeviceAccount, isTrue);
      });

      test('markUnlocked opens the gate', () async {
        final c = _container(
          flavor: flavor,
          sessionUserId: 'u1',
          store: _Store([_acct]),
        );
        final n = c.read(deviceLockProvider.notifier);
        await n.init();
        n.markUnlocked();
        expect(c.read(deviceLockProvider).unlocked, isTrue);
      });
    });
  }

  test('customer app is never locked by this gate', () async {
    final c = _container(
      flavor: AppFlavor.customer,
      sessionUserId: 'u1',
      store: _Store([_acct]),
    );
    await c.read(deviceLockProvider.notifier).init();
    expect(c.read(deviceLockProvider).hasDeviceAccount, isFalse);
  });
}
