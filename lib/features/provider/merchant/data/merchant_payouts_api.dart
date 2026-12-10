import 'package:supabase_flutter/supabase_flutter.dart';

/// Raised when a payout RPC answers `{ok:false, code}`.
///
/// 1023: a cap refusal also carries the limit it broke, and for the daily cap
/// the amount already used and what is left, so the message can show the number
/// the server enforced instead of a copy of it kept in the client.
class PayoutException implements Exception {
  PayoutException(this.code, {this.limit, this.used, this.remaining});
  final String code;
  final num? limit;
  final num? used;
  final num? remaining;
  @override
  String toString() => 'payout refused: $code';
}

Map<String, dynamic> unwrapPayoutResult(Object? res) {
  final map = Map<String, dynamic>.from(res as Map);
  if (map['ok'] != true) {
    throw PayoutException(
      (map['code'] as String?) ?? 'UNKNOWN',
      limit: map['limit'] as num?,
      used: map['used'] as num?,
      remaining: map['remaining'] as num?,
    );
  }
  return map;
}

class LedgerEntry {
  const LedgerEntry({
    required this.type,
    required this.amount,
    required this.createdAt,
    this.description,
  });

  final String type; // credit | debit | reversal
  final num amount;
  final DateTime createdAt;
  final String? description;

  /// Credits add to the balance; debits and reversals subtract (the server
  /// computes the balance the same way).
  bool get isCredit => type == 'credit';

  factory LedgerEntry.fromRow(Map<String, dynamic> row) => LedgerEntry(
    type: row['entry_type'] as String,
    amount: row['amount'] as num,
    createdAt: DateTime.parse(row['created_at'] as String),
    description: row['description'] as String?,
  );
}

class MerchantLedger {
  const MerchantLedger({
    required this.balance,
    required this.entries,
    this.merchantName = '',
  });
  final num balance;
  final List<LedgerEntry> entries;

  /// The store this ledger belongs to (get_my_merchant_ledger returns it,
  /// migration 617): the page must show which store the balance is for.
  final String merchantName;

  factory MerchantLedger.fromResult(Map<String, dynamic> map) => MerchantLedger(
    balance: map['balance'] as num,
    merchantName: map['merchant_name'] as String? ?? '',
    entries: (map['entries'] as List<dynamic>)
        .map((e) => LedgerEntry.fromRow(Map<String, dynamic>.from(e as Map)))
        .toList(),
  );
}

class PayoutRequestRow {
  const PayoutRequestRow({
    required this.id,
    required this.amount,
    required this.status,
    required this.createdAt,
    this.rejectionReason,
  });

  final String id;
  final num amount;
  final String status; // pending | approved | rejected
  final DateTime createdAt;
  final String? rejectionReason;

  factory PayoutRequestRow.fromRow(Map<String, dynamic> row) =>
      PayoutRequestRow(
        id: row['id'] as String,
        amount: row['amount'] as num,
        status: row['status'] as String,
        createdAt: DateTime.parse(row['created_at'] as String),
        rejectionReason: row['rejection_reason'] as String?,
      );
}

class MerchantPayoutsApi {
  MerchantPayoutsApi([SupabaseClient? client])
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  /// Explicit-store ledger (Area A finding 13): the caller passes the
  /// selected store. Null keeps the old behaviour — the server uses the
  /// caller's only store, or fails loud with MULTIPLE_MERCHANTS.
  Future<MerchantLedger> ledger({String? merchantId}) async =>
      MerchantLedger.fromResult(
        unwrapPayoutResult(
          await _client.rpc(
            'get_my_merchant_ledger',
            params: {'p_merchant_id': merchantId},
          ),
        ),
      );

  /// Own requests (RLS: merchant owner only), newest first.
  Future<List<PayoutRequestRow>> myRequests() async {
    final rows = await _client
        .from('merchant_payout_requests')
        .select('id,amount,status,created_at,rejection_reason')
        .order('created_at', ascending: false)
        .limit(20);
    return rows
        .map((e) => PayoutRequestRow.fromRow(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> requestPayout(
    num amount, {
    required String idempotencyKey,
  }) async {
    final Object? res;
    try {
      res = await _client.rpc(
        'merchant_request_payout',
        params: {'p_amount': amount, 'p_idempotency_key': idempotencyKey},
      );
    } on PostgrestException catch (e) {
      // 961: the request-time region gate raises (it is a trigger, so it
      // cannot answer {ok:false, code}). Map its message to the same code
      // shape the page already handles.
      if (e.message.contains('REGION_UNRESOLVED')) {
        throw PayoutException('REGION_UNRESOLVED');
      }
      rethrow;
    }
    unwrapPayoutResult(res);
  }

  /// Admin queue (region-scoped, 610 M2; the server checks the admin scope).
  Future<List<Map<String, dynamic>>> adminList({
    String status = 'pending',
  }) async {
    final map = unwrapPayoutResult(
      await _client.rpc(
        'admin_list_payout_requests',
        params: {'p_status': status},
      ),
    );
    return (map['requests'] as List<dynamic>)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  /// 1023: the caps the approve confirmation has to show. Read from the server
  /// so the number the owner sees is the number the RPC enforces; a constant
  /// here would be a copy that goes wrong the day the cap moves.
  Future<({num perRequest, num perDay})> adminPayoutLimits() async {
    final map = unwrapPayoutResult(await _client.rpc('admin_payout_limits'));
    return (
      perRequest: map['per_request'] as num,
      perDay: map['per_day'] as num,
    );
  }

  Future<void> adminReview({
    required String requestId,
    required bool approve,
    String? reason,
  }) async {
    unwrapPayoutResult(
      await _client.rpc(
        'admin_review_payout',
        params: {
          'p_request_id': requestId,
          'p_approve': approve,
          'p_reason': reason,
        },
      ),
    );
  }

  /// 601 (M3): records that the bank transfer for an approved payout was
  /// sent. No ledger change — the debit was inserted at approve time.
  Future<void> adminMarkPayoutPaid({
    required String requestId,
    String? note,
  }) async {
    unwrapPayoutResult(
      await _client.rpc(
        'admin_mark_payout_paid',
        params: {'p_request_id': requestId, 'p_note': note},
      ),
    );
  }

  /// 601 (M3): reverses an approved/paid payout and credits the amount
  /// back to the merchant ledger. A reason is required server-side.
  Future<void> adminReversePayout({
    required String requestId,
    required String reason,
  }) async {
    unwrapPayoutResult(
      await _client.rpc(
        'admin_reverse_payout',
        params: {'p_request_id': requestId, 'p_reason': reason},
      ),
    );
  }

  /// Admin withdrawal queue (605). The server checks the admin scope.
  Future<List<WithdrawalRequest>> adminListWithdrawals({
    String status = 'pending',
  }) async {
    final map = unwrapPayoutResult(
      await _client.rpc(
        'admin_list_withdrawal_requests',
        params: {'p_status': status},
      ),
    );
    return (map['requests'] as List<dynamic>)
        .map(
          (e) => WithdrawalRequest.fromRow(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }

  /// 601 (H1): approve authorizes the transfer; reject returns the held
  /// amount to the driver. A reason is required server-side on reject.
  Future<void> adminReviewWithdrawal({
    required String requestId,
    required bool approve,
    String? reason,
  }) async {
    unwrapPayoutResult(
      await _client.rpc(
        'admin_review_withdrawal',
        params: {
          'p_request_id': requestId,
          'p_approve': approve,
          'p_reason': reason,
        },
      ),
    );
  }

  /// 601 (H1): records that the bank transfer for an approved withdrawal
  /// was sent. No ledger change — the amount was deducted at request time.
  Future<void> adminMarkWithdrawalPaid({
    required String requestId,
    String? note,
  }) async {
    unwrapPayoutResult(
      await _client.rpc(
        'admin_mark_withdrawal_paid',
        params: {'p_request_id': requestId, 'p_note': note},
      ),
    );
  }
}

/// One row from `admin_list_withdrawal_requests` (605).
class WithdrawalRequest {
  const WithdrawalRequest({
    required this.id,
    required this.driverId,
    required this.amount,
    required this.status,
    required this.createdAt,
    this.driverName,
    this.method,
    this.processedAt,
    this.reviewedBy,
    this.rejectionReason,
    this.paidBy,
  });

  final String id;
  final String driverId;
  final num amount;
  final String status; // pending | approved | rejected | paid
  final DateTime createdAt;
  final String? driverName;
  final String? method;
  final DateTime? processedAt;
  final String? reviewedBy;
  final String? rejectionReason;
  final String? paidBy;

  factory WithdrawalRequest.fromRow(Map<String, dynamic> row) {
    DateTime? parseDate(Object? v) =>
        v == null ? null : DateTime.tryParse(v as String);
    return WithdrawalRequest(
      id: row['id'] as String,
      driverId: row['driver_id'] as String,
      amount: row['amount'] as num,
      status: row['status'] as String,
      createdAt: DateTime.parse(row['created_at'] as String),
      driverName: row['driver_name'] as String?,
      method: row['method'] as String?,
      processedAt: parseDate(row['processed_at']),
      reviewedBy: row['reviewed_by'] as String?,
      rejectionReason: row['rejection_reason'] as String?,
      paidBy: row['paid_by'] as String?,
    );
  }
}

String payoutErrorKey(Object e) => e is PayoutException ? e.code : '';
