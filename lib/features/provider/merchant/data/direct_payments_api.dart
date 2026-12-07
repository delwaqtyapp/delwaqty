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

/// 851's wallet read for one shop: what it can take ([available]), what the
/// platform is holding for it ([earnings] + [compensations]), what it owes
/// ([dues]) and any commission credit it paid forward ([prepaidCredit]).
class MerchantWalletSummary {
  const MerchantWalletSummary({
    required this.available,
    required this.dues,
    required this.owedToYou,
    required this.earnings,
    required this.compensations,
    required this.prepaidCredit,
    required this.earningsDirect,
    required this.duesKnown,
    this.currency = 'EGP',
  });

  factory MerchantWalletSummary.fromJson(Map<String, dynamic> row) {
    double? money(Object? v) => v is num ? v.toDouble() : null;
    return MerchantWalletSummary(
      // NULL, not 0: while a delivered order's commission row has not landed
      // the server refuses to give a headline, and a zero would read as
      // "nothing for you" instead of "not known yet".
      available: money(row['available']),
      dues: money(row['dues']) ?? 0,
      owedToYou: money(row['owed_to_you']) ?? 0,
      earnings: money(row['earnings']) ?? 0,
      compensations: money(row['compensations']) ?? 0,
      prepaidCredit: money(row['prepaid_credit']) ?? 0,
      earningsDirect: money(row['earnings_direct']) ?? 0,
      duesKnown: row['dues_known'] != false,
      currency: row['currency'] as String? ?? 'EGP',
    );
  }

  /// What he can take: platform-held money minus commission owed. Null when the
  /// server cannot say yet. Never negative.
  final double? available;
  final double dues;
  final double owedToYou;
  final double earnings;
  final double compensations;

  /// Commission already paid forward. Not part of [available].
  final double prepaidCredit;

  /// Sales paid straight to the shop. Shown by the server so it is never mixed
  /// into [available].
  final double earningsDirect;
  final bool duesKnown;
  final String currency;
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

/// The accounts the shop may be told to pay into: everything the platform lists
/// with an identifier, whatever its method.
///
/// This used to filter to instapay and vodafone_cash, which is a whitelist that
/// has to be edited every time the platform adds a method. It hid bank_transfer
/// from every shop, and `other` is legal in financial_receiving_accounts and was
/// hidden too. The list is the server's; the app's job is to show it.
List<PlatformAccount> visiblePlatformAccounts(List<PlatformAccount> accounts) =>
    accounts.where((a) => a.identifier.isNotEmpty).toList(growable: false);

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
    return visiblePlatformAccounts(
      (row['accounts'] as List)
          .map(
            (e) =>
                PlatformAccount.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(growable: false),
    );
  }

  Future<MerchantWallet> wallet({String? merchantId}) async =>
      MerchantWallet.fromJson(
        await _rpc('merchant_wallet_status', {'p_merchant_id': merchantId}),
      );

  /// 851's wallet read for the shop. merchant_wallet_status stays what it is:
  /// the commission account's state and its ledger, whose balance_after is a
  /// running total of that one ledger and not the shop's money.
  Future<MerchantWalletSummary> walletSummary({String? merchantId}) async =>
      MerchantWalletSummary.fromJson(
        await _rpc('my_wallet_summary', {
          'p_account_type': 'merchant',
          'p_account_id': merchantId,
        }),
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
