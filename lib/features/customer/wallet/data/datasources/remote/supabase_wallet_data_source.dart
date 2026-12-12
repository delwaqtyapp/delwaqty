import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/services/logger/app_logger.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_balance.dart';
import 'package:delwaqty/features/customer/wallet/domain/entities/wallet_transaction.dart';

final supabaseWalletDataSourceProvider = Provider<SupabaseWalletDataSource>((
  ref,
) {
  return SupabaseWalletDataSource(
    ref.watch(supabaseClientProvider),
    ref.watch(loggerProvider),
  );
});

class SupabaseWalletDataSource {
  SupabaseWalletDataSource(this._client, this._logger);

  final SupabaseClient _client;
  final AppLogger _logger;

  /// Active platform receiving accounts (where to send the money). Empty
  /// until the owner adds them in Admin > Receiving accounts.
  Future<List<Map<String, dynamic>>> getTopupReceivers() async {
    final res = await _client.rpc('resolve_topup_receivers');
    if (res is! Map) return const [];
    final list = res['receivers'];
    if (list is! List) return const [];
    return [
      for (final e in list)
        if (e is Map) Map<String, dynamic>.from(e),
    ];
  }

  static const String _walletsTable = 'wallets';
  static const String _transactionsTable = 'wallet_transactions';

  WalletBalance _balanceFromRow(Map<String, dynamic> row) {
    return WalletBalance(
      id: row['id'] as String,
      userId: row['user_id'] as String,
      balance: (row['balance'] as num?)?.toDouble() ?? 0.0,
      currency: row['currency'] as String? ?? 'EGP',
      updatedAt: DateTime.parse(row['updated_at'] as String),
    );
  }

  WalletTransaction _transactionFromRow(Map<String, dynamic> row) {
    final typeStr = row['type'] as String;
    final type = switch (typeStr) {
      // A tip is its own wallet line (100% to the captain, no commission),
      // never folded into a generic payment. Rows may carry it as the type
      // or as the reference type of a debit.
      'tip' => TransactionType.tip,
      'credit' => TransactionType.topup,
      'debit' when row['reference_type'] == 'tip' => TransactionType.tip,
      'debit' => TransactionType.payment,
      _ => TransactionType.values.firstWhere(
        (t) => t.name == typeStr,
        orElse: () => TransactionType.payment,
      ),
    };
    return WalletTransaction(
      id: row['id'] as String,
      walletId: row['wallet_id'] as String,
      type: type,
      amount: (row['amount'] as num).toDouble(),
      description: row['description'] as String? ?? '',
      referenceId: row['reference_id'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
    );
  }

  Future<WalletBalance> getBalance(String userId) async {
    try {
      final data = await _client
          .from(_walletsTable)
          .select()
          .eq('user_id', userId)
          .maybeSingle();

      if (data != null) {
        return _balanceFromRow(data);
      }

      final created = await _client
          .from(_walletsTable)
          .insert({'user_id': userId, 'balance': 0.0, 'currency': 'EGP'})
          .select()
          .single();

      return _balanceFromRow(created);
    } catch (e, stack) {
      _logger.e('Failed to get wallet balance', e, stack);
      rethrow;
    }
  }

  Future<List<WalletTransaction>> getTransactions(
    String userId, {
    int limit = 20,
    int offset = 0,
  }) async {
    try {
      final wallet = await _client
          .from(_walletsTable)
          .select('id')
          .eq('user_id', userId)
          .maybeSingle();

      if (wallet == null) return [];

      final data = await _client
          .from(_transactionsTable)
          .select()
          .eq('wallet_id', wallet['id'] as String)
          .order('created_at', ascending: false)
          .range(offset, offset + limit - 1);

      return (data as List)
          .map((row) => _transactionFromRow(row as Map<String, dynamic>))
          .toList();
    } catch (e, stack) {
      _logger.e('Failed to get wallet transactions', e, stack);
      rethrow;
    }
  }

  /// Submits a top-up REQUEST (create_topup_request); the wallet is credited
  /// only after the Owner approves it.
  ///
  /// The previous implementation called `wallet_topup`, which credited any
  /// authenticated caller's own wallet immediately with an arbitrary amount -
  /// free money for anyone with a signed-in session. That RPC is now revoked
  /// from authenticated/anon (migration 130); the request flow is the only
  /// customer path. The returned WalletTransaction is a local stand-in for the
  /// pending request (no ledger row exists until approval).
  Future<WalletTransaction> topUp(
    String userId,
    double amount,
    String method, {
    String? idempotencyKey,
    String? transferReference,
    Uint8List? proofBytes,
    String? proofFileName,
  }) async {
    try {
      String? proofPath;
      if (proofBytes != null && proofBytes.isNotEmpty) {
        // The bucket policy and create_topup_request both require the proof
        // to sit in the caller's own folder (first segment = auth uid).
        final uid = _client.auth.currentUser?.id ?? userId;
        final safeName = (proofFileName ?? 'proof.jpg').replaceAll(
          RegExp(r'[^A-Za-z0-9._-]'),
          '_',
        );
        proofPath = '$uid/${DateTime.now().microsecondsSinceEpoch}_$safeName';
        await _client.storage
            .from('topup-proofs')
            .uploadBinary(
              proofPath,
              proofBytes,
              fileOptions: const FileOptions(contentType: 'image/jpeg'),
            );
      }
      final ref = transferReference?.trim();
      final res = await _client.rpc(
        'create_topup_request',
        params: {
          'p_amount': amount,
          'p_payment_method': method,
          if (ref != null && ref.isNotEmpty) 'p_transfer_reference': ref,
          if (proofPath != null) 'p_proof_path': proofPath,
          'p_idempotency_key':
              idempotencyKey ??
              'topup_${DateTime.now().microsecondsSinceEpoch}',
        },
      );
      final map = Map<String, dynamic>.from(res as Map);
      if (map['ok'] != true) {
        throw StateError(
          'Wallet top-up request failed: ${map['code'] ?? 'unknown'}',
        );
      }
      final requestId = map['id'] as String?;
      return WalletTransaction(
        id: requestId ?? 'local_${DateTime.now().microsecondsSinceEpoch}',
        walletId: '',
        type: TransactionType.topup,
        amount: amount,
        description: 'Top-up request via $method (pending approval)',
        createdAt: DateTime.now(),
      );
    } catch (e, stack) {
      _logger.e('Failed to top up wallet', e, stack);
      rethrow;
    }
  }

  /// Debits the wallet through the server-side atomic RPC, which locks
  /// the row and refuses to go negative — no more double spend from two
  /// concurrent taps.
  Future<WalletTransaction> pay(
    String userId,
    double amount,
    String description, {
    String? referenceId,
    String? referenceType,
  }) async {
    try {
      final res = await _client.rpc(
        'wallet_pay',
        params: {
          'p_amount': amount,
          'p_description': description,
          'p_reference_type': referenceType,
          'p_reference_id': referenceId,
        },
      );
      final map = Map<String, dynamic>.from(res as Map);
      if (map['ok'] != true) {
        throw StateError(
          map['code'] == 'INSUFFICIENT_BALANCE'
              ? 'Insufficient balance'
              : 'Wallet payment failed',
        );
      }
      final txId = map['transaction_id'] as String?;
      if (txId != null) {
        final row = await _client
            .from(_transactionsTable)
            .select()
            .eq('id', txId)
            .maybeSingle();
        if (row != null) return _transactionFromRow(row);
      }

      final walletRow = await _client
          .from(_walletsTable)
          .select('id')
          .eq('user_id', userId)
          .maybeSingle();
      return WalletTransaction(
        id: txId ?? 'local_${DateTime.now().microsecondsSinceEpoch}',
        walletId: (walletRow?['id'] as String?) ?? '',
        type: TransactionType.payment,
        amount: amount,
        description: description,
        createdAt: DateTime.now(),
      );
    } catch (e, stack) {
      _logger.e('Failed to pay from wallet', e, stack);
      rethrow;
    }
  }

  Future<WalletTransaction?> getTransactionById(String transactionId) async {
    try {
      final data = await _client
          .from(_transactionsTable)
          .select()
          .eq('id', transactionId)
          .maybeSingle();

      if (data == null) return null;
      return _transactionFromRow(data);
    } catch (e, stack) {
      _logger.e('Failed to get transaction: $transactionId', e, stack);
      rethrow;
    }
  }
}
