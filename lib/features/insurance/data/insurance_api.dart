import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// A server answer that is not ok. Carries only the machine code.
class InsuranceException implements Exception {
  const InsuranceException(this.code);
  final String code;
  @override
  String toString() => 'InsuranceException($code)';
}

/// Localized text for a server code. Raw codes never reach the screen.
String insuranceErrorText(AppLocalizations l10n, Object? e) {
  final code = e is InsuranceException ? e.code : '';
  return switch (code) {
    'INSURANCE_DISABLED' => l10n.insInsuranceIsStoppedRightNow,
    // 1171 and 1235: the money refusals answer ok=false with a switch code instead of
    // reporting success. Without a case here both fell through to the generic sentence,
    // which is how a merchant refused for insurance read "Something went wrong. Try
    // again." until this landed. The captain code has no call site yet - driver_accept_batch
    // and driver_reserve_for_order are not wired in the app - so that case is mapped ahead
    // of its caller rather than after a report. One sentence covers both sides: the person
    // refused is being told the switch is closed, which is the same fact from either chair.
    'CAPTAIN_INSURANCE_OFF' => l10n.insInsuranceIsStoppedRightNow,
    'MERCHANT_INSURANCE_OFF' => l10n.insInsuranceIsStoppedRightNow,
    'INVALID_AMOUNT' => l10n.insTheAmountIsNotValid,
    'PROOF_REQUIRED' => l10n.insAddTheTransferScreenshotFirst,
    'INVALID_PROOF' => l10n.insTheTransferImageWasNot,
    'INSURANCE_BELOW_MINIMUM' => l10n.insTheAmountIsBelowThe,
    'TOO_MANY_PENDING' => l10n.insYouHaveTooManyTop,
    'NO_AVAILABLE_INSURANCE' => l10n.insThereIsNoFreeBalance,
    'PENDING_REQUEST_EXISTS' => l10n.insYouAlreadyHaveASettlement,
    'ACCOUNT_NUMBER_REQUIRED' => l10n.insEnterTheAccountNumberThe,
    'REQUESTED_AT_IN_PAST' => l10n.insTheTimeYouPickedHas,
    'EDIT_WINDOW_CLOSED' => l10n.insTheHalfHourForEditing,
    'NO_CAPTAIN' => l10n.insThisOrderHasNoCaptain,
    'USE_BATCH_ACCEPTANCE' => l10n.insThisOrderIsInsideA,
    'NOT_A_MERCHANT' => l10n.insNotAMerchant,
    'NOT_A_DRIVER' => l10n.insNotACaptain,
    'INVALID_STATE' => l10n.insTheOrderChangedRefreshThe,
    _ => l10n.insSomethingWentWrongTryAgain,
  };
}

Map<String, dynamic> _ok(Object? raw) {
  if (raw is! Map) throw const InsuranceException('INVALID_RESPONSE');
  final m = Map<String, dynamic>.from(raw);
  if (m['ok'] != true) {
    throw InsuranceException(m['code'] as String? ?? 'UNKNOWN');
  }
  return m;
}

List<Map<String, dynamic>> _rows(Object? v) => ((v as List?) ?? const [])
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList(growable: false);

/// What the wallet screens read: one answer from the server, no maths here.
class InsuranceOverview {
  InsuranceOverview(this.raw);
  final Map<String, dynamic> raw;

  bool get enabled => raw['enabled'] == true;

  /// On, or off but the holder still has money inside (then the screen shows
  /// only the balance and the settlement request).
  bool get visible => raw['visible'] == true;
  num get balance => (raw['balance'] as num?) ?? 0;
  num? get reserved => raw['reserved'] as num?;
  num get available => (raw['available'] as num?) ?? balance;
  num get minimum => (raw['minimum'] as num?) ?? 0;
  num? get suggested => raw['suggested'] as num?;
  bool get belowMinimum => raw['below_minimum'] == true;
  bool get withdrawalSuspended => raw['withdrawal_suspended'] == true;
  List<Map<String, dynamic>> get ledger => _rows(raw['ledger']);
  List<Map<String, dynamic>> get topups => _rows(raw['topups']);
  List<Map<String, dynamic>> get withdrawals => _rows(raw['withdrawals']);
  List<Map<String, dynamic>> get settlements => _rows(raw['settlements']);
  List<Map<String, dynamic>> get uncovered => _rows(raw['uncovered']);
}

/// How much cover a single order has right now.
class OrderCover {
  OrderCover(this.raw);
  final Map<String, dynamic> raw;
  bool get applies => raw['applies'] == true;
  bool get accepted => raw['accepted'] == true;
  num get goods => (raw['goods'] as num?) ?? 0;
  num get covered => (raw['covered'] as num?) ?? 0;
  num get shortfall => (raw['shortfall'] as num?) ?? 0;
}

typedef InsuranceRpc = Future<Object?> Function(
  String name,
  Map<String, dynamic> params,
);

class InsuranceApi {
  InsuranceApi({InsuranceRpc? call, String? Function()? userId})
    : _call =
          call ??
          ((name, params) =>
              Supabase.instance.client.rpc(name, params: params)),
      _userId = userId ?? (() => Supabase.instance.client.auth.currentUser?.id);

  final InsuranceRpc _call;
  final String? Function() _userId;

  Future<InsuranceOverview> overview({required bool captain}) async =>
      InsuranceOverview(
        _ok(
          await _call(
            captain
                ? 'driver_insurance_overview'
                : 'merchant_insurance_overview',
            captain ? const {} : {'p_merchant_id': null},
          ),
        ),
      );

  /// The accounts the platform receives transfers on (same list the
  /// commission wallet shows).
  Future<List<Map<String, dynamic>>> receivingAccounts() async {
    final m = _ok(await _call('get_active_receiving_accounts', const {}));
    return _rows(m['accounts']);
  }

  /// Uploads the transfer screenshot to the caller's own folder of the private
  /// proofs bucket and sends the top-up request that points at it.
  Future<void> requestTopup({
    required bool captain,
    required num amount,
    required Uint8List proofBytes,
    required String proofExtension,
    String? reference,
  }) async {
    final uid = _userId();
    if (uid == null) throw const InsuranceException('UNAUTHENTICATED');
    final ext = proofExtension.replaceAll(RegExp(r'[^a-z0-9]'), '');
    final path =
        '$uid/insurance_${DateTime.now().millisecondsSinceEpoch}.'
        '${ext.isEmpty ? 'jpg' : ext}';
    try {
      await Supabase.instance.client.storage
          .from('topup-proofs')
          .uploadBinary(path, proofBytes);
    } catch (_) {
      throw const InsuranceException('PROOF_UPLOAD_FAILED');
    }
    _ok(
      await _call(
        captain
            ? 'driver_insurance_topup_request'
            : 'merchant_insurance_topup_request',
        {
          'p_amount': amount,
          'p_reference': (reference == null || reference.isEmpty)
              ? null
              : reference,
          'p_proof_path': path,
        },
      ),
    );
  }

  /// Settlement request for the whole free balance (the only way out).
  Future<void> requestSettlement({
    required DateTime at,
    required String account,
  }) async {
    _ok(
      await _call('request_insurance_settlement', {
        'p_requested_at': at.toUtc().toIso8601String(),
        'p_payout_account_number': account,
      }),
    );
  }

  Future<void> editSettlementNumber(String id, String number) async {
    _ok(
      await _call('edit_settlement_request_number', {
        'p_request_id': id,
        'p_new_number': number,
      }),
    );
  }

  Future<OrderCover> orderCover(String orderId) async => OrderCover(
    _ok(await _call('order_insurance_cover', {'p_order_id': orderId})),
  );

  Future<void> acceptOrderShortfall(String orderId) async {
    _ok(
      await _call('merchant_accept_order_shortfall', {'p_order_id': orderId}),
    );
  }

  // ── admin ────────────────────────────────────────────────────────────────
  Future<Map<String, dynamic>> adminQueue() async =>
      _ok(await _call('admin_insurance_queue', const {}));

  Future<void> reviewTopup({
    required bool captain,
    required String id,
    required bool approve,
    String? reason,
  }) async {
    _ok(
      await _call(
        captain
            ? 'owner_review_driver_insurance_topup'
            : 'owner_review_merchant_insurance_topup',
        {'p_topup_id': id, 'p_approve': approve, 'p_reason': reason},
      ),
    );
  }

  Future<void> decideSettlement({
    required String id,
    required bool approve,
    String? reason,
    String? transferWindow,
  }) async {
    _ok(
      await _call('owner_decide_settlement_request', {
        'p_request_id': id,
        'p_decision': approve ? 'approved' : 'postponed',
        'p_reason': reason,
        'p_transfer_window': transferWindow,
      }),
    );
  }

  Future<void> reviewWithdrawal({
    required bool captain,
    required String id,
    required bool approve,
    String? reason,
  }) async {
    _ok(
      await _call(
        captain
            ? 'admin_review_driver_insurance_withdraw'
            : 'admin_review_merchant_insurance_withdraw',
        {'p_withdrawal_id': id, 'p_approve': approve, 'p_reason': reason},
      ),
    );
  }

  Future<String> proofUrl(String path) => Supabase.instance.client.storage
      .from('topup-proofs')
      .createSignedUrl(path, 60);
}

final insuranceApiProvider = Provider<InsuranceApi>((ref) => InsuranceApi());

final driverInsuranceOverviewProvider =
    FutureProvider.autoDispose<InsuranceOverview>(
      (ref) => ref.watch(insuranceApiProvider).overview(captain: true),
    );

final merchantInsuranceOverviewProvider =
    FutureProvider.autoDispose<InsuranceOverview>(
      (ref) => ref.watch(insuranceApiProvider).overview(captain: false),
    );
