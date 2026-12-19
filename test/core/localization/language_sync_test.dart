import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/constants/storage_keys.dart';
import 'package:delwaqty/core/localization/language_sync.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';

/// users.language used to be written only at signup, so an in-app language
/// change never reached the server. These tests pin the rule that replaced it:
/// push on every change, keep what the server refused, retry it later, drop it
/// on sign-out, and never let two quick switches land out of order.
class _Harness {
  _Harness(this.prefs);

  final SharedPreferencesService prefs;
  final List<String> pushed = [];
  late final LanguageSync sync;
  bool offline = false;
  bool slow = false;
  String? userId = 'user-1';
  String current = 'ar';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<_Harness> makeHarness({
    String? userId = 'user-1',
    String current = 'ar',
    Map<String, Object> initial = const {},
  }) async {
    SharedPreferences.setMockInitialValues(initial);
    final prefs = SharedPreferencesService(
      await SharedPreferences.getInstance(),
    );
    final harness = _Harness(prefs)
      ..userId = userId
      ..current = current;
    harness.sync = LanguageSync(
      prefs: prefs,
      push: ({required String userId, required String language}) async {
        if (harness.slow) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        if (harness.offline) throw Exception('offline');
        harness.pushed.add(language);
      },
      signedInUserId: () => harness.userId,
      currentLanguageCode: () => harness.current,
    );
    return harness;
  }

  String? pending(_Harness h) =>
      h.prefs.getString(key: LanguageSync.pendingKey);

  test('a change is pushed to the server and leaves nothing pending', () async {
    final h = await makeHarness();
    await h.sync.record('ru');
    expect(h.pushed, ['user-1:ru']);
    expect(pending(h), isNull);
  });

  test('a refused change is kept and retried on the next sync', () async {
    final h = await makeHarness();
    h.offline = true;
    await h.sync.record('ru');
    expect(h.pushed, isEmpty);
    expect(pending(h), 'ru');

    h.offline = false;
    await h.sync.sync();
    expect(h.pushed, ['ru']);
    expect(pending(h), isNull);
  });

  test('the pending value wins over the language currently rendered', () async {
    final h = await makeHarness(
      current: 'de',
      initial: {LanguageSync.pendingKey: 'ru'},
    );
    await h.sync.sync();
    expect(h.pushed, ['ru']);
    expect(pending(h), isNull);
  });

  test('with nothing pending, sync writes the language in use', () async {
    final h = await makeHarness(current: 'uk');
    await h.sync.sync();
    expect(h.pushed, ['uk']);
  });

  test('signed out, sync writes nothing and record parks the choice', () async {
    final h = await makeHarness(userId: null);
    await h.sync.sync();
    expect(h.pushed, isEmpty);

    await h.sync.record('pl');
    expect(h.pushed, isEmpty);
    expect(pending(h), 'pl');
  });

  test('the code is normalized before it is sent', () async {
    final h = await makeHarness();
    await h.sync.record('AR-eg');
    expect(h.pushed, ['ar']);
    expect(pending(h), isNull);
  });

  test('an empty code is ignored rather than sent', () async {
    final h = await makeHarness();
    await h.sync.record('  ');
    expect(h.pushed, isEmpty);
    expect(pending(h), isNull);
  });

  test('signing out drops a parked choice, so it never reaches the next '
      'account', () async {
    final h = await makeHarness(userId: null);
    await h.sync.record('ru');
    expect(pending(h), 'ru');

    // Sign-out: the parked value belonged to the session that is ending.
    await h.sync.clearPending();
    expect(pending(h), isNull);

    // A different person signs in with the app rendering English.
    h
      ..userId = 'user-b'
      ..current = 'en';
    await h.sync.sync();
    expect(h.pushed, ['en'], reason: 'user-b must get its own language');
    expect(pending(h), isNull);
  });

  test(
    'a parked value does not survive a restart into another account',
    () async {
      // The write fails while signed in, then the process dies before anything
      // can clear the parked value: no sign-out is ever observed.
      final first = await makeHarness(userId: 'user-a', current: 'ar');
      first.offline = true;
      await first.sync.record('ru');
      expect(pending(first), 'ru');

      // Restart: a new LanguageSync over the same storage, a different person.
      final second = await makeHarness(
        userId: 'user-b',
        current: 'en',
        initial: {
          LanguageSync.pendingKey: 'ru',
          StorageKeys.pendingLanguageSyncUser: 'user-a',
        },
      );
      await second.sync.sync();

      expect(
        second.pushed,
        isEmpty,
        reason: "user-a's choice must not be pushed",
      );
      expect(pending(second), isNull, reason: 'and it must not be kept either');
    },
  );

  test('a parked value does survive a restart into the same account', () async {
    final restarted = await makeHarness(
      userId: 'user-a',
      current: 'en',
      initial: {
        LanguageSync.pendingKey: 'ru',
        StorageKeys.pendingLanguageSyncUser: 'user-a',
      },
    );
    await restarted.sync.sync();
    expect(restarted.pushed, [
      'ru',
    ], reason: 'the same person keeps the choice');
    expect(pending(restarted), isNull);
  });

  test('two quick switches are written in order', () async {
    final h = await makeHarness();
    h.slow = true;

    final first = h.sync.record('ru');
    final second = h.sync.record('de');
    await Future.wait([first, second]);

    expect(h.pushed, ['ru', 'de'], reason: 'the last choice must land last');
    expect(pending(h), isNull);
  });

  test('storage holds the pending key under the declared constant', () {
    expect(LanguageSync.pendingKey, StorageKeys.pendingLanguageSync);
  });
}
