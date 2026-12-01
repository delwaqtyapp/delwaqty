import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;

import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart'
    show biometricLoginIdentifier;
import 'package:delwaqty/domain/entities/user.dart';

/// The signed-in user's role list from the `my_roles()` RPC (migration 554).
///
/// `primary` is `users.role` (what the server and RLS see). `extra` holds the
/// additional app roles an owner granted. Both are plain role strings.
class MyRoles {
  const MyRoles({required this.primary, this.extra = const []});

  final String? primary;
  final List<String> extra;

  /// Nothing to show: no extra role. This is the answer for guests, for any
  /// error, and for every user while the multi-role flag is off.
  static const none = MyRoles(primary: null);

  bool get hasExtra => primary != null && extra.isNotEmpty;

  /// Parses the RPC result defensively. Anything unexpected is [none].
  /// The primary role is never listed twice, and unknown or empty values are
  /// dropped.
  factory MyRoles.fromJson(Object? json) {
    if (json is! Map) return none;
    final primary = json['primary'];
    if (primary is! String || primary.isEmpty) return none;
    final raw = json['extra'];
    final extra = <String>[];
    if (raw is List) {
      for (final r in raw) {
        if (r is String && r.isNotEmpty && r != primary && !extra.contains(r)) {
          extra.add(r);
        }
      }
    }
    return MyRoles(primary: primary, extra: extra);
  }
}

/// Test seam: replaces the RPC call.
typedef MyRolesFetcher = Future<Object?> Function();

final myRolesFetcherProvider = Provider<MyRolesFetcher>(
  (ref) =>
      () async => Supabase.instance.client.rpc('my_roles'),
);

/// Fails closed: a guest, a missing function, a network error or a malformed
/// answer all give [MyRoles.none], so nothing extra is ever shown by mistake.
final myRolesProvider = FutureProvider.autoDispose<MyRoles>((ref) async {
  try {
    return MyRoles.fromJson(await ref.read(myRolesFetcherProvider)());
  } catch (_) {
    return MyRoles.none;
  }
});

/// What the user signs in with, for the "Your accounts" card. Uses the app's
/// own login rule ([biometricLoginIdentifier]): username, then a real email
/// (never the technical phone_<digits>@delwaqty.app one), then users.phone.
/// The typed contact number is never a login, so it is never shown. Null
/// hides the row.
String? accountLoginLabel(User user) => biometricLoginIdentifier(
  username: user.username,
  email: user.email,
  phone: user.phone,
);
