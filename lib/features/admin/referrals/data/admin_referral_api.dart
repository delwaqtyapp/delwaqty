import 'package:flutter_riverpod/flutter_riverpod.dart';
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

/// One page of codes, plus what the screen needs to ask for the next one.
///
/// [regionUnresolved] is the count of codes the caller may not see because
/// their inviter has no resolvable region. The server counts them rather than
/// dropping them silently: a short list with no explanation reads as "there are
/// no more", which is a different fact from "some are outside what you cover".
class AdminReferralPage {
  const AdminReferralPage({
    required this.codes,
    required this.hasMore,
    required this.nextBeforeCreatedAt,
    required this.nextBeforeCode,
    required this.regionUnresolved,
  });

  const AdminReferralPage.empty()
    : codes = const [],
      hasMore = false,
      nextBeforeCreatedAt = null,
      nextBeforeCode = null,
      regionUnresolved = 0;

  final List<AdminReferralCode> codes;
  final bool hasMore;
  final DateTime? nextBeforeCreatedAt;
  final String? nextBeforeCode;
  final int regionUnresolved;
}

/// A refusal the server named. [code] is the server's own string
/// (FORBIDDEN, NOTE_REQUIRED, CODE_NOT_FOUND, ALREADY_REVOKED, INVALID_CODE,
/// REGION_FORBIDDEN, REGION_UNKNOWN), so the screen shows copy for the case
/// that actually happened instead of one generic failure.
class AdminReferralRefusal implements Exception {
  const AdminReferralRefusal(this.code);

  final String code;

  @override
  String toString() => 'AdminReferralRefusal($code)';
}

/// Admin surface over the 1025 RPCs. Both are gated on REFERRAL_REVOKE by the
/// server, and both are region-scoped there; nothing here decides who may act.
class AdminReferralApi {
  AdminReferralApi([SupabaseClient? client])
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  /// One page of codes, newest first.
  ///
  /// [before]/[beforeCode] are the keyset cursor from the previous page, and
  /// [code] is an exact lookup. Both exist because revocation is final: without
  /// them an admin could only ever reach the newest page, and an abused older
  /// code would be unreachable from the panel.
  Future<AdminReferralPage> list({
    int limit = 50,
    DateTime? before,
    String? beforeCode,
    String? code,
  }) async {
    final res = await _client.rpc(
      'admin_list_referral_codes',
      params: {
        'p_limit': limit,
        'p_before_created_at': before?.toUtc().toIso8601String(),
        'p_before_code': beforeCode,
        'p_code': code,
      },
    );
    final map = res is Map ? Map<String, dynamic>.from(res) : const {};
    if (map['ok'] != true) {
      throw AdminReferralRefusal((map['code'] as String?) ?? 'GENERIC');
    }
    final rows = (map['codes'] as List?) ?? const [];
    final codes = rows
        .whereType<Map>()
        .map((r) => AdminReferralCode.fromMap(Map<String, dynamic>.from(r)))
        .toList();
    return AdminReferralPage(
      codes: codes,
      hasMore: map['has_more'] == true,
      nextBeforeCreatedAt: DateTime.tryParse(
        (map['next_before_created_at'] as String?) ?? '',
      )?.toLocal(),
      nextBeforeCode: map['next_before_code'] as String?,
      regionUnresolved: (map['region_unresolved'] as num?)?.toInt() ?? 0,
    );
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

/// Injected rather than constructed in the screen, so a test can override it
/// through ProviderScope and exercise loading, refusal and cancellation states.
final adminReferralApiProvider = Provider<AdminReferralApi>(
  (ref) => AdminReferralApi(),
);
