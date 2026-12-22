import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/constants/storage_keys.dart';
import 'package:delwaqty/core/localization/admin_locale_provider.dart';
import 'package:delwaqty/core/localization/dynamic_locale.dart';
import 'package:delwaqty/core/localization/locale_provider.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/domain/usecases/user/get_user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';

/// The one write this class makes: `users.language`.
typedef LanguagePush = Future<void> Function({
  required String userId,
  required String language,
});

/// Keeps `users.language` in step with the language the app is rendering in.
///
/// The switch used to save on the device only, so the server kept whatever was
/// written at signup. Anything the server renders for a person - notification
/// text today - read the wrong value for everyone who changed language inside
/// the app. This pushes the choice on every change and keeps the last value the
/// server refused in a pending slot, so a change made offline, or during a
/// dropped connection, lands on the next sign-in, the next language change, or
/// the next time the app comes back to the foreground.
///
/// Two rules the parked value obeys:
/// - It belongs to the session that made it. Signing out drops it, so a choice
///   parked by one person can never be pushed onto whoever signs in next.
/// - Writes are serialized. Two quick switches cannot land out of order, and a
///   failed write cannot stall the ones behind it.
///
/// The class takes its three dependencies as functions rather than reading
/// providers itself, so both rules are testable without an auth session.
class LanguageSync {
  LanguageSync({
    required SharedPreferencesService prefs,
    required LanguagePush push,
    required String? Function() signedInUserId,
    required String Function() currentLanguageCode,
  }) : _prefs = prefs,
       _push = push,
       _signedInUserId = signedInUserId,
       _currentLanguageCode = currentLanguageCode;

  final SharedPreferencesService _prefs;
  final LanguagePush _push;
  final String? Function() _signedInUserId;
  final String Function() _currentLanguageCode;

  static const String pendingKey = StorageKeys.pendingLanguageSync;

  /// The tail of the write queue: one write at a time, in the order asked.
  Future<void> _tail = Future<void>.value();

  /// The language the server has not accepted yet, if any.
  String? get pendingCode => _prefs.getString(key: pendingKey);

  /// The account the parked language belongs to.
  String? get pendingUserId =>
      _prefs.getString(key: StorageKeys.pendingLanguageSyncUser);

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _tail.then((_) => action());
    // Swallow a failure in the chain itself so one refused write cannot leave
    // every later write waiting behind it. The failure is still handled by
    // _recordNow, which parks the value.
    _tail = next.then((_) {}, onError: (Object _) {});
    return next;
  }

  /// Sends [code] to the server, or keeps it for later if that fails.
  Future<void> record(String code) => _enqueue(() => _recordNow(code));

  /// Retries the pending value, or writes the current language when nothing is
  /// pending. Does nothing while signed out.
  Future<void> sync() => _enqueue(_syncNow);

  /// Drops a parked choice. Called on sign-out: the value was parked by the
  /// session that is ending, and must not follow the account that comes next.
  Future<void> clearPending() => _enqueue(() async {
    await _prefs.remove(key: pendingKey);
    await _prefs.remove(key: StorageKeys.pendingLanguageSyncUser);
  });

  Future<void> _recordNow(String code) async {
    final normalized = normalizeLanguageCode(code);
    if (normalized.isEmpty) return;
    final userId = _signedInUserId();
    if (userId == null) {
      // Signed out: there is nobody to write it to, and the device is the only
      // place that knows what the person picked before they had an account.
      await _prefs.saveString(key: pendingKey, value: normalized);
      return;
    }
    try {
      await _push(userId: userId, language: normalized);
      await _prefs.remove(key: pendingKey);
      await _prefs.remove(key: StorageKeys.pendingLanguageSyncUser);
    } catch (_) {
      // Offline or refused: keep it, with the account it belongs to, so a crash
      // or a force-quit cannot hand one person's choice to the next person who
      // signs in. Sign-out and a successful write both clear it.
      await _prefs.saveString(key: pendingKey, value: normalized);
      await _prefs.saveString(
        key: StorageKeys.pendingLanguageSyncUser,
        value: userId,
      );
    }
  }

  Future<void> _syncNow() async {
    final userId = _signedInUserId();
    if (userId == null) return;
    final pending = pendingCode;
    if (pending != null && pending.isNotEmpty) {
      // A parked value belongs to the account that parked it. If the account
      // that is signed in now is a different one - after a crash, a force-quit,
      // or a sign-out the app never saw - the value is dropped rather than
      // written onto this account.
      final owner = pendingUserId;
      if (owner != null && owner != userId) {
        // Cleared directly: clearPending() would enqueue behind the write that
        // is running now, and waiting on it here would deadlock the queue.
        await _prefs.remove(key: pendingKey);
        await _prefs.remove(key: StorageKeys.pendingLanguageSyncUser);
        return;
      }
      await _recordNow(pending);
      return;
    }
    final code = _currentLanguageCode();
    if (code.isEmpty) return;
    await _recordNow(code);
  }
}

class _LanguageSyncResumeObserver extends WidgetsBindingObserver {
  _LanguageSyncResumeObserver(this.onResume);

  final VoidCallback onResume;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResume();
  }
}

/// Keeps one [LanguageSync] alive per app and wires it to the moments a write is
/// due: a language change, a sign-in, a sign-out, and the app coming back to the
/// foreground after a failed attempt.
LanguageSync _buildLanguageSync(Ref ref, {required bool admin}) {
  final selection = admin
      ? adminLocaleSelectionProvider
      : localeSelectionProvider;
  final sync = LanguageSync(
    prefs: ref.watch(sharedPreferencesProvider),
    push: ({required String userId, required String language}) => ref
        .read(userRepositoryProvider)
        .updateLanguage(userId: userId, language: language),
    signedInUserId: () {
      final auth = ref.read(authStateProvider);
      return auth is AuthAuthenticated ? auth.user.id : null;
    },
    // Each app falls back to its own selection: the admin app renders the admin
    // locale, so it must never read the customer one.
    currentLanguageCode: () => ref.read(selection).locale.languageCode,
  );

  ref.listen<LocaleSelection>(selection, (previous, next) {
    if (previous != null &&
        previous.locale.languageCode == next.locale.languageCode) {
      return;
    }
    unawaited(sync.record(next.locale.languageCode));
  });

  ref.listen<AuthState>(authStateProvider, (previous, next) {
    final wasSignedIn = previous is AuthAuthenticated;
    final isSignedIn = next is AuthAuthenticated;
    if (isSignedIn && !wasSignedIn) {
      unawaited(sync.sync());
    } else if (!isSignedIn && wasSignedIn) {
      unawaited(sync.clearPending());
    }
  });

  final observer = _LanguageSyncResumeObserver(() => unawaited(sync.sync()));
  WidgetsBinding.instance.addObserver(observer);
  ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
  unawaited(sync.sync());
  return sync;
}

/// The customer, driver and provider apps.
final languageSyncProvider = Provider<LanguageSync>(
  (ref) => _buildLanguageSync(ref, admin: false),
);

/// The admin app, which keeps its own language selection.
final adminLanguageSyncProvider = Provider<LanguageSync>(
  (ref) => _buildLanguageSync(ref, admin: true),
);
