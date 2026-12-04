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

/// One settled order's money, as recorded in platform_commissions (730).
/// dueBucket is 'drivers' (an open driver obligation owes the merchant),
/// 'platform' (no open obligation and no ledger credit yet) or 'credited'
/// (the obligation settled or a platform-ledger credit exists for the order).
class EntitlementOrder {
  const EntitlementOrder({
    required this.orderId,
    required this.orderRef,
    required this.status,
    required this.paymentMethod,
    required this.gross,
    required this.rate,
    required this.commission,
    required this.net,
    required this.currency,
    required this.dueBucket,
    required this.ledgerCredited,
    this.obligationStatus,
    this.obligationAmount,
    required this.createdAt,
  });

  factory EntitlementOrder.fromJson(Map<String, dynamic> row) =>
      EntitlementOrder(
        orderId: row['order_id'] as String,
        orderRef: row['order_ref'] as String? ?? '',
        status: row['status'] as String? ?? '',
        paymentMethod: row['payment_method'] as String? ?? '',
        gross: row['gross'] as num,
        rate: row['rate'] as num,
        commission: row['commission'] as num,
        net: row['net'] as num,
        currency: row['currency'] as String? ?? 'EGP',
        dueBucket: row['due_bucket'] as String? ?? 'platform',
        ledgerCredited: row['ledger_credited'] == true,
        obligationStatus: row['obligation_status'] as String?,
        obligationAmount: row['obligation_amount'] as num?,
        createdAt: DateTime.parse(row['created_at'] as String),
      );

  final String orderId, orderRef, status, paymentMethod, currency, dueBucket;
  final num gross, rate, commission, net;
  final bool ledgerCredited;
  final String? obligationStatus;
  final num? obligationAmount;
  final DateTime createdAt;

  /// Still owed to the merchant for this order.
  bool get isDue => dueBucket != 'credited';
}

/// Totals over the merchant's recorded orders (730).
class EntitlementTotals {
  const EntitlementTotals({
    required this.ordersCount,
    required this.grossTotal,
    required this.commissionTotal,
    required this.netTotal,
    required this.dueDrivers,
    required this.duePlatform,
    required this.credited,
    required this.netDue,
  });

  factory EntitlementTotals.fromJson(Map<String, dynamic> row) =>
      EntitlementTotals(
        ordersCount: row['orders_count'] as num,
        grossTotal: row['gross_total'] as num,
        commissionTotal: row['commission_total'] as num,
        netTotal: row['net_total'] as num,
        dueDrivers: row['due_drivers'] as num,
        duePlatform: row['due_platform'] as num,
        credited: row['credited'] as num,
        netDue: row['net_due'] as num,
      );

  final num ordersCount,
      grossTotal,
      commissionTotal,
      netTotal,
      dueDrivers,
      duePlatform,
      credited,
      netDue;
}

/// One platform-ledger entry (merchant_ledger): a credit is money the
/// platform owes the merchant, a debit is money already paid out.
class PlatformLedgerEntry {
  const PlatformLedgerEntry({
    required this.entryType,
    required this.orderRef,
    required this.amount,
    this.description,
    required this.createdAt,
  });

  factory PlatformLedgerEntry.fromJson(Map<String, dynamic> row) =>
      PlatformLedgerEntry(
        entryType: row['entry_type'] as String,
        orderRef: row['order_ref'] as String? ?? '',
        amount: row['amount'] as num,
        description: row['description'] as String?,
        createdAt: DateTime.parse(row['created_at'] as String),
      );

  final String entryType, orderRef;
  final num amount;
  final String? description;
  final DateTime createdAt;

  bool get isCredit => entryType == 'credit';
}

/// Everything the merchant is owed, in one read (730): the prepaid
/// commission wallet, the platform settlement ledger, and the per-order
/// commission rows with their due state. Read-only; moves no money.
class MerchantEntitlements {
  const MerchantEntitlements({
    required this.merchantId,
    required this.merchantName,
    required this.settlementModel,
    required this.prepaidBalance,
    required this.prepaidState,
    required this.prepaidLedger,
    required this.platformBalance,
    required this.platformEntries,
    required this.orders,
    required this.totals,
  });

  factory MerchantEntitlements.fromJson(Map<String, dynamic> row) {
    final prepaid = Map<String, dynamic>.from(row['prepaid'] as Map);
    final platform = Map<String, dynamic>.from(row['platform_ledger'] as Map);
    return MerchantEntitlements(
      merchantId: row['merchant_id'] as String,
      merchantName: row['merchant_name'] as String? ?? '',
      settlementModel: row['settlement_model'] as String? ?? '',
      prepaidBalance: prepaid['balance'] as num,
      prepaidState: (prepaid['state'] as Map)['state'] as String? ?? 'open',
      prepaidLedger: (prepaid['ledger'] as List)
          .map(
            (e) =>
                WalletLedgerEntry.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(growable: false),
      platformBalance: platform['balance'] as num,
      platformEntries: (platform['entries'] as List)
          .map(
            (e) => PlatformLedgerEntry.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList(growable: false),
      orders: (row['orders'] as List)
          .map(
            (e) =>
                EntitlementOrder.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(growable: false),
      totals: EntitlementTotals.fromJson(
        Map<String, dynamic>.from(row['totals'] as Map),
      ),
    );
  }

  final String merchantId, merchantName, settlementModel, prepaidState;
  final num prepaidBalance, platformBalance;
  final List<WalletLedgerEntry> prepaidLedger;
  final List<PlatformLedgerEntry> platformEntries;
  final List<EntitlementOrder> orders;
  final EntitlementTotals totals;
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

  /// What the merchant is owed, in one read (730). Read-only.
  Future<MerchantEntitlements> entitlements({String? merchantId}) async =>
      MerchantEntitlements.fromJson(
        await _rpc('my_merchant_entitlements', {'p_merchant_id': merchantId}),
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
