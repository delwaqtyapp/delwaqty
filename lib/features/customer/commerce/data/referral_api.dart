import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Referral status for the current user (727): their invite code, whether
/// the free weekly delivery is active right now, and how many friends joined.
/// Silent by design: the server never says why the benefit is off.
class ReferralStatus {
  const ReferralStatus({
    required this.code,
    required this.eligible,
    required this.inviteCount,
  });

  final String code;
  final bool eligible;
  final int inviteCount;

  factory ReferralStatus.fromMap(Map<String, dynamic> map) => ReferralStatus(
    code: map['code'] as String? ?? '',
    eligible: map['eligible'] as bool? ?? false,
    inviteCount: map['invite_count'] as int? ?? 0,
  );
}

/// Null while loading, on error, or when the user is signed out — the
/// invite card hides instead of showing an error.
final referralStatusProvider = FutureProvider.autoDispose<ReferralStatus?>((
  ref,
) async {
  try {
    final res = await ref.watch(supabaseClientProvider).rpc('referral_status');
    if (res is! Map) return null;
    return ReferralStatus.fromMap(Map<String, dynamic>.from(res));
  } catch (_) {
    return null;
  }
});

class ReferralApi {
  ReferralApi([SupabaseClient? client])
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  /// Register the invite code the user signed up with. Best-effort: a
  /// failure must never block signup, so this swallows errors and answers
  /// false instead of throwing.
  Future<bool> register(String code) async {
    final trimmed = code.trim();
    if (trimmed.isEmpty) return false;
    try {
      final res = await _client.rpc(
        'register_referral',
        params: {'p_code': trimmed},
      );
      if (res is Map) {
        return (Map<String, dynamic>.from(res)['ok'] as bool?) ?? false;
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}
