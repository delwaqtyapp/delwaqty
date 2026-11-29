import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Deposit and payment records for one order (migration 486). The app only
/// records transfers made outside it; the merchant confirms each one.
class OrderPaymentsRepository {
  OrderPaymentsRepository(this._client);

  final SupabaseClient _client;

  static const String proofsBucket = 'topup-proofs';

  Future<Map<String, dynamic>> summary(String orderId) async {
    final res = await _client.rpc(
      'order_payment_summary',
      params: {'p_order_id': orderId},
    );
    return Map<String, dynamic>.from(res as Map);
  }

  Future<List<Map<String, dynamic>>> payments(String orderId) async {
    final rows = await _client
        .from('order_payments')
        .select()
        .eq('order_id', orderId)
        .order('created_at', ascending: false);
    return [for (final r in rows) Map<String, dynamic>.from(r)];
  }

  Future<List<Map<String, dynamic>>> accounts(String merchantId) async {
    final rows = await _client
        .from('merchant_payment_accounts')
        .select()
        .eq('merchant_id', merchantId)
        .order('created_at');
    return [for (final r in rows) Map<String, dynamic>.from(r)];
  }

  Future<String?> merchantIdOfOrder(String orderId) async {
    final row = await _client
        .from('orders')
        .select('merchant_id')
        .eq('id', orderId)
        .maybeSingle();
    return row?['merchant_id'] as String?;
  }

  Future<void> setDeposit(String orderId, {double? amount, double? percent}) =>
      _client.rpc(
        'merchant_set_order_deposit',
        params: {
          'p_order_id': orderId,
          'p_amount': amount,
          'p_percent': percent,
        },
      );

  Future<void> submit({
    required String orderId,
    required String kind,
    required double amount,
    required String method,
    String? reference,
    Uint8List? proofBytes,
    String? proofName,
    String? accountId,
    required String idempotencyKey,
  }) async {
    String? proofPath;
    if (proofBytes != null && proofBytes.isNotEmpty) {
      final uid = _client.auth.currentUser?.id ?? 'unknown';
      final safe = (proofName ?? 'proof.jpg').replaceAll(
        RegExp(r'[^A-Za-z0-9._-]'),
        '_',
      );
      proofPath = '$uid/${DateTime.now().microsecondsSinceEpoch}_$safe';
      await _client.storage
          .from(proofsBucket)
          .uploadBinary(
            proofPath,
            proofBytes,
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          );
    }
    await _client.rpc(
      'customer_submit_order_payment',
      params: {
        'p_order_id': orderId,
        'p_kind': kind,
        'p_amount': amount,
        'p_method': method,
        'p_transfer_reference': reference,
        'p_proof_path': proofPath,
        'p_idempotency_key': idempotencyKey,
        if (accountId != null) 'p_account_id': accountId,
      },
    );
  }

  Future<void> decide(
    String paymentId, {
    required bool confirm,
    String? reason,
  }) => _client.rpc(
    'merchant_decide_order_payment',
    params: {
      'p_payment_id': paymentId,
      'p_confirm': confirm,
      'p_reason': reason,
    },
  );

  Future<void> saveAccount({
    required String merchantId,
    required String method,
    required String displayName,
    String? accountName,
    String? accountNumber,
    String? instructions,
    bool isActive = true,
    String? id,
  }) => _client.rpc(
    'merchant_upsert_payment_account',
    params: {
      'p_merchant_id': merchantId,
      'p_method': method,
      'p_display_name': displayName,
      'p_account_name': accountName,
      'p_account_number': accountNumber,
      'p_instructions': instructions,
      'p_is_active': isActive,
      'p_id': id,
    },
  );

  Future<String> proofUrl(String path) =>
      _client.storage.from(proofsBucket).createSignedUrl(path, 600);
}

final orderPaymentsRepositoryProvider = Provider<OrderPaymentsRepository>(
  (ref) => OrderPaymentsRepository(ref.watch(supabaseClientProvider)),
);

final orderPaymentSummaryProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>(
      (ref, orderId) =>
          ref.watch(orderPaymentsRepositoryProvider).summary(orderId),
    );

final orderPaymentsListProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>(
      (ref, orderId) =>
          ref.watch(orderPaymentsRepositoryProvider).payments(orderId),
    );

final merchantPaymentAccountsProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>(
      (ref, merchantId) =>
          ref.watch(orderPaymentsRepositoryProvider).accounts(merchantId),
    );
