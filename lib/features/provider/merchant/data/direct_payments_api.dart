import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Contains only the machine code, never a payee or an RPC payload.
class DirectPaymentException implements Exception {
  const DirectPaymentException(this.code);
  final String code;
  @override
  String toString() => 'DirectPaymentException($code)';
}

Map<String, dynamic> directResult(Object? value) {
  if (value is! Map) throw const DirectPaymentException('INVALID_RESPONSE');
  final result = Map<String, dynamic>.from(value);
  if (result['ok'] != true) {
    throw DirectPaymentException(result['code'] as String? ?? 'UNKNOWN');
  }
  return result;
}

class DirectMethod {
  const DirectMethod({
    required this.id,
    required this.kind,
    required this.masked,
    this.label,
  });
  factory DirectMethod.fromJson(Map<String, dynamic> row) => DirectMethod(
    id: row['id'] as String,
    kind: row['kind'] as String,
    masked: row['payee_masked'] as String,
    label: row['label'] as String?,
  );
  final String id, kind, masked;
  final String? label;
}

class DirectMethods {
  const DirectMethods({required this.enabled, required this.methods});
  factory DirectMethods.fromJson(Map<String, dynamic> row) => DirectMethods(
    enabled: row['direct_enabled'] as bool,
    methods: (row['methods'] as List)
        .map((e) => DirectMethod.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(growable: false),
  );
  final bool enabled;
  final List<DirectMethod> methods;
}

class WalletLedgerEntry {
  const WalletLedgerEntry({
    required this.kind,
    required this.orderRef,
    required this.amount,
    required this.balanceAfter,
    required this.createdAt,
  });
  factory WalletLedgerEntry.fromJson(Map<String, dynamic> row) =>
      WalletLedgerEntry(
        kind: row['kind'] as String,
        orderRef: row['order_ref'] as String? ?? '',
        amount: row['amount'] as num,
        balanceAfter: row['balance_after'] as num,
        createdAt: DateTime.parse(row['created_at'] as String),
      );
  final String kind, orderRef;
  final num amount, balanceAfter;
  final DateTime createdAt;
}

class WalletTopup {
  const WalletTopup({
    required this.id,
    required this.amount,
    required this.status,
    required this.createdAt,
  });
  factory WalletTopup.fromJson(Map<String, dynamic> row) => WalletTopup(
    id: row['id'] as String,
    amount: row['amount'] as num,
    status: row['status'] as String,
    createdAt: DateTime.parse(row['created_at'] as String),
  );
  final String id, status;
  final num amount;
  final DateTime createdAt;
}

/// state is one of open, grace, warning, locked.
class MerchantWallet {
  const MerchantWallet({
    required this.state,
    required this.balance,
    required this.debt,
    required this.debtCap,
    required this.graceEndsAt,
    required this.ledger,
    required this.topups,
  });
  factory MerchantWallet.fromJson(Map<String, dynamic> row) {
    final st = Map<String, dynamic>.from(row['status'] as Map);
    final ends = st['grace_ends_at'] as String?;
    return MerchantWallet(
      state: st['state'] as String,
      balance: st['balance'] as num,
      debt: st['debt'] as num,
      debtCap: st['debt_cap'] as num?,
      graceEndsAt: ends == null ? null : DateTime.parse(ends),
      ledger: (row['ledger'] as List)
          .map(
            (e) =>
                WalletLedgerEntry.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(growable: false),
      topups: (row['topups'] as List)
          .map((e) => WalletTopup.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(growable: false),
    );
  }
  final String state;
  final num balance, debt;
  final num? debtCap;
  final DateTime? graceEndsAt;
  final List<WalletLedgerEntry> ledger;
  final List<WalletTopup> topups;

  bool get locked => state == 'locked';
}

/// A platform receiving account (InstaPay / Vodafone Cash) for wallet top-ups.
/// Read live from the existing active-accounts RPC; never stored in the app.
class PlatformAccount {
  const PlatformAccount({
    required this.method,
    required this.name,
    required this.identifier,
  });
  factory PlatformAccount.fromJson(Map<String, dynamic> row) => PlatformAccount(
    method: row['method'] as String? ?? '',
    name: (row['display_name'] as String? ?? '').trim(),
    identifier: (row['account_identifier'] as String? ?? '').trim(),
  );
  final String method, name, identifier;
}

class PendingHandoff {
  const PendingHandoff({
    required this.orderId,
    required this.orderRef,
    required this.amount,
    required this.state,
    required this.isDriver,
    required this.myConfirmed,
    this.merchantId,
    this.merchantName,
  });
  factory PendingHandoff.fromJson(Map<String, dynamic> row) => PendingHandoff(
    orderId: row['order_id'] as String,
    orderRef: row['order_ref'] as String,
    amount: row['amount'] as num,
    state: row['state'] as String,
    isDriver: row['role'] == 'driver',
    myConfirmed: row['my_confirmed'] == true,
    merchantId: row['merchant_id'] as String?,
    merchantName: (row['merchant_name'] as String?)?.trim(),
  );
  final String orderId, orderRef, state;
  final num amount;
  final bool isDriver, myConfirmed;

  /// Which shop the handoff belongs to; null only while the server predates
  /// the shop-context field. A shop-scoped list hides unattributed rows.
  final String? merchantId, merchantName;
  bool get hasComplaint => state == 'complaint';
}

/// The merchant's own commission top-up outcome: requested versus credited
/// amount plus the owner's review trail. Read from the 544 list RPC.
/// 833: one open remittance obligation, exactly as the two frozen read RPCs
/// return it. Every derived value stays the server's: [state] is its verdict,
/// [minutesUntilDue] is measured against its clock (negative when late), and
/// [orderRef] is the same `left(order_id::text, 8)` the wallet ledger already
/// shows. Nothing here is recomputed in Dart, because a phone clock or a client
/// guess would disagree with the side that actually settles the money.
class OpenObligation {
  const OpenObligation({
    required this.obligationId,
    required this.amount,
    required this.currency,
    required this.owedTo,
    required this.status,
    required this.state,
    required this.minutesUntilDue,
    this.orderId,
    this.orderRef,
    this.counterpartyName,
    this.dueAt,
    this.driverConfirmedAt,
    this.merchantConfirmedAt,
    this.extensionRequestedAt,
  });

  /// [captainSide] picks which name the row carries. The two RPCs mirror each
  /// other, and each sends only its own: `merchant_name` on the captain's card,
  /// `captain_name` on the shop's list. Reading either one first would put the
  /// captain's own name where the shop's belongs.
  factory OpenObligation.fromRow(
    Map<String, dynamic> row, {
    required bool captainSide,
  }) {
    DateTime? ts(Object? v) =>
        v == null ? null : DateTime.tryParse(v.toString());
    final rawName =
        row[captainSide ? 'merchant_name' : 'captain_name'] as String?;
    final name = rawName?.trim();
    return OpenObligation(
      obligationId: row['obligation_id'] as String,
      orderId: row['order_id'] as String?,
      orderRef: (row['order_ref'] as String?)?.trim(),
      counterpartyName: (name == null || name.isEmpty) ? null : name,
      amount: (row['amount'] as num?)?.toDouble() ?? 0,
      currency: (row['currency'] as String?) ?? 'EGP',
      owedTo: (row['owed_to'] as String?) ?? 'merchant',
      status: (row['status'] as String?) ?? 'open',
      state: (row['state'] as String?) ?? '',
      minutesUntilDue: (row['minutes_until_due'] as num?)?.toInt() ?? 0,
      dueAt: ts(row['due_at']),
      driverConfirmedAt: ts(row['driver_confirmed_at']),
      merchantConfirmedAt: ts(row['merchant_confirmed_at']),
      extensionRequestedAt: ts(row['extension_requested_at']),
    );
  }

  final String obligationId;
  final double amount;
  final String currency;
  final String owedTo, status, state;
  final int minutesUntilDue;

  /// Null on ride obligations (833 ships the order path only), so the screens
  /// render [orderRef] and never assume an order exists.
  final String? orderId, orderRef;

  /// `captain_name` on the shop's list, `merchant_name` on the captain's card.
  /// Null only when the row genuinely has no name: render the fallback label.
  final String? counterpartyName;
  final DateTime? dueAt, driverConfirmedAt, merchantConfirmedAt;
  final DateTime? extensionRequestedAt;

  bool get isDisputed => state == 'disputed' || status == 'disputed';

  /// The two states where the shop has work to do.
  bool get awaitingShop =>
      state == 'awaiting_merchant' || state == 'overdue_merchant';

  /// The captain still has to hand the cash over.
  bool get awaitingCaptainHandover =>
      state == 'awaiting_handover' || state == 'overdue_captain';

  bool get captainIsLate => state == 'overdue_captain';
  bool get shopIsLate => state == 'overdue_merchant';
}

class CommissionTopup {
  const CommissionTopup({
    required this.id,
    required this.amount,
    required this.status,
    required this.createdAt,
    this.reference,
    this.approvedAmount,
    this.reviewReason,
    this.reviewProofPath,
  });
  factory CommissionTopup.fromJson(Map<String, dynamic> row) => CommissionTopup(
    id: row['id'] as String,
    amount: row['amount'] as num,
    status: row['status'] as String? ?? 'pending',
    createdAt: row['created_at'] is String
        ? DateTime.parse(row['created_at'] as String)
        : DateTime.now(),
    reference: row['reference'] as String?,
    approvedAmount: row['approved_amount'] as num?,
    reviewReason: row['review_reason'] as String?,
    reviewProofPath: row['review_proof_path'] as String?,
  );
  final String id, status;
  final num amount;
  final DateTime createdAt;
  final String? reference;
  final num? approvedAmount;
  final String? reviewReason, reviewProofPath;
}

typedef DirectRpc = Future<Object?> Function(
  String name,
  Map<String, dynamic> params,
);
final directPaymentsApiProvider = Provider<DirectPaymentsApi>(
  (ref) => DirectPaymentsApi(),
);

/// No payees are persisted, logged, or cached by this adapter.
class DirectPaymentsApi {
  DirectPaymentsApi({DirectRpc? call, String? Function()? userId})
    : _userId =
          userId ??
          (() {
            try {
              return Supabase.instance.client.auth.currentUser?.id;
            } catch (_) {
              // Supabase not initialized (early boot or tests): treat as
              // signed out, never as another account.
              return null;
            }
          }),
      _call =
          call ??
          ((name, params) =>
              Supabase.instance.client.rpc(name, params: params));
  final DirectRpc _call;
  final String? Function() _userId;

  /// The signed-in user, used to scope on-device request keys.
  String? get currentUserId => _userId();
  Future<Map<String, dynamic>> _rpc(
    String name,
    Map<String, dynamic> params,
  ) async => directResult(await _call(name, params));
  Future<DirectMethods> methods({String? merchantId}) async =>
      DirectMethods.fromJson(
        await _rpc('merchant_list_payment_methods', {
          'p_merchant_id': merchantId,
        }),
      );
  Future<void> addMethod(
    String kind,
    String payee,
    String? label, {
    String? merchantId,
  }) async {
    await _rpc('merchant_set_payment_method', {
      'p_kind': kind,
      'p_payee': payee.trim(),
      'p_label': label,
      'p_merchant_id': merchantId,
    });
  }

  Future<void> removeMethod(String id) async {
    await _rpc('merchant_remove_payment_method', {'p_id': id});
  }

  Future<void> setEnabled(bool enabled, {String? merchantId}) async {
    await _rpc('merchant_set_direct_enabled', {
      'p_enabled': enabled,
      'p_merchant_id': merchantId,
    });
  }

  Future<Map<String, dynamic>> getOrder(String id) =>
      _rpc('direct_payment_context', {'p_order_id': id});
  Future<List<String>> driverOrders() async {
    final row = await _rpc('driver_direct_orders', {});
    return (row['orders'] as List)
        .map((e) => (e as Map)['order_id'] as String)
        .toList(growable: false);
  }

  Future<void> start(String id, String methodId) async {
    await _rpc('start_direct_payment', {
      'p_order_id': id,
      'p_method_id': methodId,
    });
  }

  Future<void> proposeFee(String id, num fee) async {
    await _rpc('merchant_propose_delivery_fee', {
      'p_order_id': id,
      'p_fee': fee,
    });
  }

  Future<void> driverRespond(String id, bool accept) async {
    await _rpc('driver_respond_delivery_fee', {
      'p_order_id': id,
      'p_accept': accept,
    });
  }

  Future<Map<String, dynamic>> customerRespond(String id, bool accept) => _rpc(
    'customer_respond_delivery_total',
    {'p_order_id': id, 'p_accept': accept},
  );
  Future<void> respondQuote(
    String id, {
    required String actor,
    required bool accept,
    required String quoteId,
    required num fee,
    num? total,
  }) async {
    await _rpc('respond_direct_quote', {
      'p_order_id': id,
      'p_actor': actor,
      'p_accept': accept,
      'p_quote_id': quoteId,
      'p_expected_fee': fee,
      'p_expected_total': total,
    });
  }

  Future<Map<String, dynamic>> payee(String id) =>
      _rpc('direct_payment_payee', {'p_order_id': id});
  Future<void> markPaid(String id) async {
    await _rpc('customer_mark_paid', {'p_order_id': id});
  }

  Future<void> confirmReceived(String id) async {
    await _rpc('merchant_confirm_payment_received', {'p_order_id': id});
  }

  Future<void> reportNotReceived(String id) async {
    await _rpc('merchant_report_payment_not_received', {'p_order_id': id});
  }

  Future<List<PlatformAccount>> platformAccounts() async {
    final row = await _rpc('get_active_receiving_accounts', {});
    return (row['accounts'] as List)
        .map(
          (e) => PlatformAccount.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .where(
          (a) =>
              a.identifier.isNotEmpty &&
              (a.method == 'instapay' || a.method == 'vodafone_cash'),
        )
        .toList(growable: false);
  }

  Future<MerchantWallet> wallet({String? merchantId}) async =>
      MerchantWallet.fromJson(
        await _rpc('merchant_wallet_status', {'p_merchant_id': merchantId}),
      );

  Future<List<CommissionTopup>> commissionTopups({String? merchantId}) async {
    final row = await _rpc('merchant_list_commission_topups', {
      'p_merchant_id': merchantId,
    });
    return (row['topups'] as List)
        .map(
          (e) => CommissionTopup.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(growable: false);
  }

  // Short-lived on purpose: the link opens externally and must not become a
  // long-lived bearer token to the owner's screenshot. Never store or log it.
  Future<String> topupProofUrl(String path) => Supabase.instance.client.storage
      .from('topup-proofs')
      .createSignedUrl(path, 60);

  /// [idempotencyKey] makes a retry after a lost response return the first request.
  Future<void> requestTopup(
    num amount, {
    String? reference,
    String? merchantId,
    String? idempotencyKey,
  }) async {
    await _rpc('merchant_request_commission_topup', {
      'p_amount': amount,
      'p_reference': reference,
      'p_proof_path': null,
      'p_merchant_id': merchantId,
      'p_idempotency_key': idempotencyKey,
    });
  }

  /// 833: the shop's open obligations. An explicit [merchantId] that is not the
  /// caller's own shop raises `not_authorized` on the server, which arrives
  /// here as an exception. It must never be read as "nothing owed", so this
  /// never turns a failure into an empty list.
  Future<List<OpenObligation>> merchantOpenObligations({String? merchantId}) =>
      _obligationList('merchant_list_open_obligations', {
        'p_merchant_id': merchantId,
      }, captainSide: false);

  /// 833: the captain's own open obligations: the shop's cash and the
  /// platform's commission.
  Future<List<OpenObligation>> captainOpenObligations() =>
      _obligationList('captain_open_obligations', const {}, captainSide: true);

  /// 833: the shop grants one more hour. The server moves `due_at` and clears
  /// the captain's request stamp; the app never adds time itself.
  Future<void> grantRemittanceExtension(String obligationId) => _write(
    'merchant_grant_remittance_extension',
    {'p_obligation_id': obligationId},
  );

  /// 749 as amended by 833: the captain asks the shop for more time. It is a
  /// request stamp and a notification; only the shop's grant moves `due_at`.
  Future<void> requestRemittanceExtension(String obligationId) => _write(
    'driver_request_remittance_extension',
    {'p_obligation_id': obligationId},
  );

  /// 833: the captain asks the shop to issue a remittance code, so that after
  /// handing the cash over he has a way forward instead of only waiting.
  Future<void> requestRemittanceCode(String obligationId) => _write(
    'driver_request_remittance_code',
    {'p_obligation_id': obligationId},
  );

  /// A 833 write: a refusal must never look like a success, so an explicit
  /// `ok: false` raises its code. A void reply or a bare row is the server
  /// saying it went through, which is what the older write RPCs return.
  Future<void> _write(String name, Map<String, dynamic> params) async {
    final raw = await _call(name, params);
    if (raw is Map && raw['ok'] == false) {
      throw DirectPaymentException(raw['code'] as String? ?? 'UNKNOWN');
    }
  }

  Future<List<OpenObligation>> _obligationList(
    String name,
    Map<String, dynamic> params, {
    required bool captainSide,
  }) async {
    final raw = await _call(name, params);
    if (raw is! List) {
      // A jsonb error object from a server that predates 833 is a failure, not
      // an empty list.
      throw const DirectPaymentException('INVALID_RESPONSE');
    }
    return raw
        .map(
          (e) => OpenObligation.fromRow(
            Map<String, dynamic>.from(e as Map),
            captainSide: captainSide,
          ),
        )
        .toList(growable: false);
  }

  Future<List<PendingHandoff>> pendingHandoffs() async {
    final row = await _rpc('my_pending_handoffs', {});
    return (row['items'] as List)
        .map(
          (e) => PendingHandoff.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(growable: false);
  }

  Future<void> confirmHandoff(String orderId) async {
    await _rpc('confirm_handoff', {'p_order_id': orderId});
  }

  Future<void> handoffComplaint(String orderId, String reason) async {
    await _rpc('driver_file_handoff_complaint', {
      'p_order_id': orderId,
      'p_reason': reason,
    });
  }

  Future<void> resolveDispute(String id, String outcome) async {
    await _rpc('owner_resolve_direct_dispute', {
      'p_order_id': id,
      'p_outcome': outcome,
    });
  }

  Future<void> setLimits(
    num min,
    num max, {
    int? confirmMinutes,
    int? quoteMinutes,
  }) async {
    await _rpc('owner_set_direct_payment_limits', {
      'p_fee_min': min,
      'p_fee_max': max,
      'p_confirm_minutes': confirmMinutes,
      'p_quote_ttl_minutes': quoteMinutes,
    });
  }

  Future<void> setLive(bool live) async {
    await _rpc('owner_set_direct_payment_live', {'p_live': live});
  }
}
