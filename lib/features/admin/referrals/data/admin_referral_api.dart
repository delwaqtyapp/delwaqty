import 'package:supabase_flutter/supabase_flutter.dart';

/// One invite code as the admin panel sees it (1025).
///
/// `free_deliveries_used` is the count of rewards this inviter has already
/// received. It is shown, never changed: cancelling a code stops new
/// redemptions and leaves every reward already paid alone.
class AdminReferralCode {
  const AdminReferralCode({
    required this.code,
    required this.inviterName,
    required this.inviterPhone,
    required this.createdAt,
    required this.revokedAt,
    required this.revocationReason,
    required this.invites,
    required this.freeDeliveriesUsed,
  });

  final String code;
  final String inviterName;
  final String inviterPhone;
  final DateTime? createdAt;
  final DateTime? revokedAt;
  final String? revocationReason;
  final int invites;
  final int freeDeliveriesUsed;

  bool get isRevoked => revokedAt != null;

  factory AdminReferralCode.fromMap(Map<String, dynamic> map) {
    DateTime? parse(Object? v) =>
        v is String ? DateTime.tryParse(v)?.toLocal() : null;
    return AdminReferralCode(
      code: (map['code'] as String?) ?? '',
      inviterName: (map['inviter_name'] as String?) ?? '',
      inviterPhone: (map['inviter_phone'] as String?) ?? '',
      createdAt: parse(map['created_at']),
      revokedAt: parse(map['revoked_at']),
      revocationReason: map['revocation_reason'] as String?,
      invites: (map['invites'] as num?)?.toInt() ?? 0,
      freeDeliveriesUsed: (map['free_deliveries_used'] as num?)?.toInt() ?? 0,
    );
  }
}

/// A refusal the server named. [code] is the server's own string
/// (FORBIDDEN, NOTE_REQUIRED, CODE_NOT_FOUND, ALREADY_REVOKED, INVALID_CODE),
/// so the screen shows copy for the case that actually happened instead of
/// one generic failure.
class AdminReferralRefusal implements Exception {
  const AdminReferralRefusal(this.code);

  final String code;

  @override
  String toString() => 'AdminReferralRefusal($code)';
}

/// Admin surface over the 1025 RPCs. Both are gated on REFERRAL_REVOKE by the
/// server; nothing here decides who may act.
class AdminReferralApi {
  AdminReferralApi([SupabaseClient? client])
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<List<AdminReferralCode>> list({int limit = 50}) async {
    final res = await _client.rpc(
      'admin_list_referral_codes',
      params: {'p_limit': limit},
    );
    final map = res is Map ? Map<String, dynamic>.from(res) : const {};
    if (map['ok'] != true) {
      throw AdminReferralRefusal((map['code'] as String?) ?? 'GENERIC');
    }
    final rows = (map['codes'] as List?) ?? const [];
    return rows
        .whereType<Map>()
        .map((r) => AdminReferralCode.fromMap(Map<String, dynamic>.from(r)))
        .toList();
  }

  /// Cancels [code] and returns how many rewards were kept: the server counts
  /// the inviter's paid free deliveries and reports the number back. It never
  /// removes them.
  Future<int> revoke({required String code, required String reason}) async {
    final res = await _client.rpc(
      'admin_revoke_referral_code',
      params: {'p_code': code, 'p_reason': reason},
    );
    final map = res is Map ? Map<String, dynamic>.from(res) : const {};
    if (map['ok'] != true) {
      throw AdminReferralRefusal((map['code'] as String?) ?? 'GENERIC');
    }
    return (map['paid_rewards_kept'] as num?)?.toInt() ?? 0;
  }
}
