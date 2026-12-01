import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';

class DeviceLockState {
  const DeviceLockState({
    required this.unlocked,
    required this.hasDeviceAccount,
  });

  final bool unlocked;

  /// True when this phone reopened with a saved account's session and the
  /// fingerprint lock must be passed before the app opens.
  final bool hasDeviceAccount;

  bool get isLocked => hasDeviceAccount && !unlocked;

  DeviceLockState copyWith({bool? unlocked, bool? hasDeviceAccount}) {
    return DeviceLockState(
      unlocked: unlocked ?? this.unlocked,
      hasDeviceAccount: hasDeviceAccount ?? this.hasDeviceAccount,
    );
  }
}

/// User id of the session the Supabase client restored from disk at launch,
/// or null when nobody is signed in. Overridden in tests.
final persistedSessionUserIdProvider = Provider<String?>((ref) {
  try {
    return Supabase.instance.client.auth.currentSession?.user.id;
  } catch (_) {
    return null;
  }
});

final deviceLockProvider =
    NotifierProvider<DeviceLockNotifier, DeviceLockState>(
      DeviceLockNotifier.new,
    );

class DeviceLockNotifier extends Notifier<DeviceLockState> {
  @override
  DeviceLockState build() {
    return const DeviceLockState(unlocked: false, hasDeviceAccount: false);
  }

  /// Called once at cold start. The lock applies to the admin, driver and
  /// provider apps (not web, not the customer app) when the phone reopens
  /// with a restored session whose account was saved with a fingerprint.
  /// A signed-out phone, or an account that never turned the fingerprint on,
  /// opens as before.
  ///
  /// Bounded by a timeout so a slow secure storage cannot hang start-up.
  /// If the storage cannot be read while a session exists, the lock stays ON:
  /// the unlock page can still be passed with the phone's own fingerprint or
  /// PIN, and "Use another account" signs out.
  Future<void> init() async {
    const open = DeviceLockState(unlocked: false, hasDeviceAccount: false);
    if (kIsWeb || ref.read(appFlavorProvider) == AppFlavor.customer) {
      state = open;
      return;
    }
    final userId = ref.read(persistedSessionUserIdProvider);
    if (userId == null) {
      state = open;
      return;
    }
    try {
      final accounts = await ref
          .read(savedSessionStoreProvider)
          .accounts()
          .timeout(const Duration(seconds: 5));
      final saved = accounts.any((a) => a.userId == userId);
      state = DeviceLockState(unlocked: false, hasDeviceAccount: saved);
    } catch (e) {
      debugPrint('Device lock init could not read saved accounts: $e');
      state = const DeviceLockState(unlocked: false, hasDeviceAccount: true);
    }
  }

  /// Marks the app as unlocked. Called after the fingerprint check passes or
  /// when the member chooses another account (the session is signed out).
  void markUnlocked() {
    state = state.copyWith(unlocked: true);
  }
}

/// Router gate shared by every app. While the lock is on, EVERY location
/// except the unlock page goes to the unlock page, auth routes included: a
/// locked phone that lands on /login before [DeviceLockNotifier.init] ran
/// must still end on the unlock page. Returns null when the gate does not
/// apply. The only way off the page is a passed fingerprint or "Use another
/// account", both of which mark the gate unlocked first.
String? deviceLockRedirect({
  required bool isWeb,
  required DeviceLockState lock,
  required String location,
}) {
  if (isWeb || !lock.isLocked) return null;
  return location == '/device-unlock' ? null : '/device-unlock';
}
